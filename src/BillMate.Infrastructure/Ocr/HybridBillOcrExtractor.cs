using System.Globalization;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using BillMate.Application.Common.Exceptions;
using BillMate.Application.Common.Interfaces;
using Microsoft.Extensions.Configuration;
using UglyToad.PdfPig;

namespace BillMate.Infrastructure.Ocr;

public sealed class OcrOptions
{
    public const string SectionName = "Ocr";
    public string? GeminiApiKey { get; set; }
    public string GeminiModel { get; set; } = "gemini-2.5-flash";
}

/// <summary>
/// Hybrid purchase bill extractor: uses Gemini Flash Vision when Ocr:GeminiApiKey is configured,
/// and falls back to 100% free Apache-2.0 PdfPig text extraction for digital PDFs.
/// </summary>
public sealed partial class HybridBillOcrExtractor : IBillOcrExtractor
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);
    private static readonly HttpClient SharedHttp = new() { Timeout = TimeSpan.FromSeconds(45) };
    private readonly OcrOptions _options;

    public HybridBillOcrExtractor(IConfiguration configuration)
    {
        var section = configuration.GetSection(OcrOptions.SectionName);
        _options = new OcrOptions
        {
            GeminiApiKey = section[nameof(OcrOptions.GeminiApiKey)],
            GeminiModel = string.IsNullOrWhiteSpace(section[nameof(OcrOptions.GeminiModel)])
                ? "gemini-2.5-flash"
                : section[nameof(OcrOptions.GeminiModel)]!
        };
    }

    public async Task<ExtractedBillData> ExtractAsync(
        Stream fileStream,
        string fileName,
        string contentType,
        CancellationToken ct = default)
    {
        using var ms = new MemoryStream();
        await fileStream.CopyToAsync(ms, ct);
        var bytes = ms.ToArray();
        if (bytes.Length == 0)
            throw new AppException("OCR_001", "Uploaded bill file is empty.");

        if (!string.IsNullOrWhiteSpace(_options.GeminiApiKey))
        {
            return await ExtractWithGeminiAsync(bytes, fileName, contentType, ct);
        }

        var ext = Path.GetExtension(fileName).ToLowerInvariant();
        if (ext == ".pdf" || string.Equals(contentType, "application/pdf", StringComparison.OrdinalIgnoreCase))
        {
            return ExtractWithPdfPig(bytes);
        }

        throw new AppException(
            "OCR_002",
            "Image bill scanning requires Ocr:GeminiApiKey to be configured. Digital PDF bills work without an API key.");
    }

    private async Task<ExtractedBillData> ExtractWithGeminiAsync(
        byte[] bytes,
        string fileName,
        string contentType,
        CancellationToken ct)
    {
        var mime = ResolveMimeType(fileName, contentType);
        var base64 = Convert.ToBase64String(bytes);

        var payload = new
        {
            contents = new[]
            {
                new
                {
                    parts = new object[]
                    {
                        new
                        {
                            text = "Extract the vendor/supplier name, supplier invoice number, and all purchased line items from this vendor bill. For each line item return itemName, skuOrCode (if printed), quantity, unitCost (rate per unit before tax), and taxAmount (total GST/tax for that line, or 0 if not shown)."
                        },
                        new
                        {
                            inline_data = new
                            {
                                mime_type = mime,
                                data = base64
                            }
                        }
                    }
                }
            },
            generationConfig = new
            {
                responseMimeType = "application/json",
                responseSchema = new
                {
                    type = "OBJECT",
                    properties = new
                    {
                        vendorName = new { type = "STRING" },
                        supplierInvoiceNo = new { type = "STRING" },
                        lines = new
                        {
                            type = "ARRAY",
                            items = new
                            {
                                type = "OBJECT",
                                properties = new
                                {
                                    itemName = new { type = "STRING" },
                                    skuOrCode = new { type = "STRING" },
                                    quantity = new { type = "NUMBER" },
                                    unitCost = new { type = "NUMBER" },
                                    taxAmount = new { type = "NUMBER" }
                                },
                                required = new[] { "itemName", "quantity", "unitCost" }
                            }
                        }
                    },
                    required = new[] { "lines" }
                }
            }
        };

        var url = $"https://generativelanguage.googleapis.com/v1beta/models/{_options.GeminiModel}:generateContent?key={Uri.EscapeDataString(_options.GeminiApiKey!)}";
        using var resp = await SharedHttp.PostAsJsonAsync(url, payload, JsonOpts, ct);
        if (!resp.IsSuccessStatusCode)
        {
            _ = await resp.Content.ReadAsStringAsync(ct);
            throw new AppException("OCR_003", $"Gemini OCR request failed with status {(int)resp.StatusCode}.");
        }

        using var doc = await JsonDocument.ParseAsync(await resp.Content.ReadAsStreamAsync(ct), cancellationToken: ct);
        var text = doc.RootElement
            .GetProperty("candidates")[0]
            .GetProperty("content")
            .GetProperty("parts")[0]
            .GetProperty("text")
            .GetString();

        if (string.IsNullOrWhiteSpace(text))
            return new ExtractedBillData(null, null, [], "GeminiFlash");

        var parsed = JsonSerializer.Deserialize<GeminiBillPayload>(text, JsonOpts);
        var lines = (parsed?.Lines ?? [])
            .Where(l => !string.IsNullOrWhiteSpace(l.ItemName))
            .Select(l => new ExtractedBillLine(l.ItemName.Trim(), l.SkuOrCode, l.Quantity, l.UnitCost, l.TaxAmount))
            .ToArray();

        return new ExtractedBillData(parsed?.VendorName, parsed?.SupplierInvoiceNo, lines, "GeminiFlash");
    }

    public static ExtractedBillData ExtractWithPdfPig(byte[] pdfBytes)
    {
        using var doc = PdfDocument.Open(pdfBytes);
        var allLines = new List<string>();
        foreach (var page in doc.GetPages())
        {
            var words = page.GetWords().ToList();
            if (words.Count == 0)
            {
                var fallbackText = page.Text;
                if (!string.IsNullOrWhiteSpace(fallbackText))
                    allLines.AddRange(fallbackText.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries));
                continue;
            }

            var groupedRows = words
                .GroupBy(w => Math.Round(w.BoundingBox.Bottom / 4.0) * 4.0)
                .OrderByDescending(g => g.Key);

            foreach (var row in groupedRows)
            {
                var lineText = string.Join(" ", row.OrderBy(w => w.BoundingBox.Left).Select(w => w.Text));
                if (!string.IsNullOrWhiteSpace(lineText))
                    allLines.Add(lineText.Trim());
            }
        }

        string? vendorName = allLines.FirstOrDefault(l =>
            l.Length >= 3 &&
            !l.Contains("TAX INVOICE", StringComparison.OrdinalIgnoreCase) &&
            !l.Contains("INVOICE", StringComparison.OrdinalIgnoreCase));

        string? invoiceNo = null;
        var parsedLines = new List<ExtractedBillLine>();

        foreach (var line in allLines)
        {
            if (invoiceNo is null)
            {
                var invMatch = InvoiceNoRegex().Match(line);
                if (invMatch.Success)
                    invoiceNo = invMatch.Groups[1].Value.Trim();
            }

            var rowMatch = PdfLineItemRegex().Match(line);
            if (rowMatch.Success &&
                decimal.TryParse(rowMatch.Groups["qty"].Value, NumberStyles.Number, CultureInfo.InvariantCulture, out var qty) &&
                decimal.TryParse(rowMatch.Groups["rate"].Value, NumberStyles.Number, CultureInfo.InvariantCulture, out var rate))
            {
                var name = rowMatch.Groups["name"].Value.Trim();
                if (name.Length < 2 ||
                    name.Contains("total", StringComparison.OrdinalIgnoreCase) ||
                    name.Contains("subtotal", StringComparison.OrdinalIgnoreCase) ||
                    name.Contains("gst", StringComparison.OrdinalIgnoreCase))
                    continue;

                decimal tax = 0m;
                if (rowMatch.Groups["tax"].Success)
                    decimal.TryParse(rowMatch.Groups["tax"].Value, NumberStyles.Number, CultureInfo.InvariantCulture, out tax);

                parsedLines.Add(new ExtractedBillLine(name, null, qty, rate, tax));
            }
        }

        return new ExtractedBillData(vendorName, invoiceNo, parsedLines, "PdfPig");
    }

    private static string ResolveMimeType(string fileName, string contentType)
    {
        if (!string.IsNullOrWhiteSpace(contentType) && contentType != "application/octet-stream")
            return contentType;

        return Path.GetExtension(fileName).ToLowerInvariant() switch
        {
            ".pdf" => "application/pdf",
            ".png" => "image/png",
            ".webp" => "image/webp",
            _ => "image/jpeg"
        };
    }

    [GeneratedRegex(@"(?:Invoice\s*(?:No|#|Number)|Bill\s*(?:No|#))\s*[:\-]?\s*([A-Za-z0-9\-\/]+)", RegexOptions.IgnoreCase)]
    private static partial Regex InvoiceNoRegex();

    [GeneratedRegex(@"^(?<name>[A-Za-z0-9][A-Za-z0-9\s\-\/\(\)\.]{1,60}?)\s+(?<qty>\d+(?:\.\d+)?)\s+(?<rate>\d+(?:\.\d+)?)(?:\s+(?<tax>\d+(?:\.\d+)?))?(?:\s+\d+(?:\.\d+)?)?$", RegexOptions.Compiled)]
    private static partial Regex PdfLineItemRegex();

    private sealed record GeminiBillPayload(string? VendorName, string? SupplierInvoiceNo, List<GeminiLine>? Lines);
    private sealed record GeminiLine(string ItemName, string? SkuOrCode, decimal Quantity, decimal UnitCost, decimal TaxAmount);
}
