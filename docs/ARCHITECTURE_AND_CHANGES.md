# BillMate — Implemented Features & Architecture Changes

This document summarizes the multi-tenant SaaS architecture, Super Admin portal, retail inventory/purchasing enhancements, AI/OCR bill scanning, and in-app PDF viewer implemented in **BillMate**.

---

## 1. Multi-Tenant SaaS & PostgreSQL Row-Level Security (RLS)
- **Domain Lifecycle** ([Business.cs](../src/BillMate.Domain/Entities/Business.cs), [DomainEnums.cs](../src/BillMate.Domain/Enums/DomainEnums.cs)):
  - Added `ShopCode` (unique per shop), `Status` (`Trial`, `Active`, `Suspended`), and `SubscriptionExpiresAt`.
- **Database & EF Core Isolation**:
  - `AppDbContext` applies a global `!IsDeleted && BusinessId == _tenantContext.BusinessId` query filter across all tenant entities plus a `SaveChangesAsync` cross-tenant write guard ([AppDbContext.cs](../src/BillMate.Infrastructure/Persistence/AppDbContext.cs)).
  - `RlsConnectionInterceptor` sets PostgreSQL session variables (`app.current_business_id`, `app.bypass_rls`) on every Npgsql command ([RlsConnectionInterceptor.cs](../src/BillMate.Infrastructure/Persistence/Interceptors/RlsConnectionInterceptor.cs)).
  - Migrations [20261207131353_AddMultiTenantAndRls.cs](../src/BillMate.Infrastructure/Persistence/Migrations/20261207131353_AddMultiTenantAndRls.cs) and [20261207135125_AddSupplierPaymentsAndPoBalances.cs](../src/BillMate.Infrastructure/Persistence/Migrations/20261207135125_AddSupplierPaymentsAndPoBalances.cs) enable and force `tenant_isolation` RLS policies on all 28 tenant tables.
- **Tenant-Safe Authentication** ([AuthFeatures.cs](../src/BillMate.Application/Features/Auth/AuthFeatures.cs)):
  - `LoginCommand` supports `ShopCode + Email + Password` (allowing the same email across multiple shops).
  - `PinLoginCommand` is strictly scoped to a single `BusinessId` / `ShopCode`.
  - Middleware in [Program.cs](../src/BillMate.Api/Program.cs) immediately blocks API requests from `Suspended` or expired shops.
- **Cloud-Ready MAUI Client**:
  - Added [ShopLoginPage.xaml](../src/BillMate.App/Views/ShopLoginPage.xaml), dynamic shop-staff loading in [PinLoginPage.xaml](../src/BillMate.App/Views/PinLoginPage.xaml), refresh-token auth in [ClientServices.cs](../src/BillMate.ClientCore/Services/ClientServices.cs), and tenant-scoped clearing in [OfflineLocalStore.cs](../src/BillMate.ClientCore/Offline/OfflineLocalStore.cs).
  - Removed local `BackendSupervisor` startup and Hangfire background jobs for lean cloud hosting.

---

## 2. Super Admin Portal (`BillMate.AdminWeb`) & Hosting
- **Super Admin API** ([SuperAdminFeatures.cs](../src/BillMate.Application/Features/SuperAdmin/SuperAdminFeatures.cs)):
  - `POST /api/v1/auth/superadmin/login`
  - `GET /api/v1/superadmin/shops` (search & status filter with user/invoice counts)
  - `POST /api/v1/superadmin/shops` (onboards a new shop and provisions default roles, GST slabs, HSN/SAC codes, and expense categories via `TenantProvisioner`)
  - `PATCH /api/v1/superadmin/shops/{id}/status` (activate, suspend, or extend trial/subscription)
  - `POST /api/v1/superadmin/shops/{id}/reset-admin` (reset shop owner password/PIN)
- **Blazor Web Portal** (`src/BillMate.AdminWeb`):
  - [Login.razor](../src/BillMate.AdminWeb/Components/Pages/Login.razor) and [Shops.razor](../src/BillMate.AdminWeb/Components/Pages/Shops.razor).
- **Production Hosting**:
  - [BillMate.Api/Dockerfile](../src/BillMate.Api/Dockerfile), [BillMate.AdminWeb/Dockerfile](../src/BillMate.AdminWeb/Dockerfile), [docker-compose.prod.yml](../docker-compose.prod.yml) (PostgreSQL 16 + API + AdminWeb + Caddy), and [Caddyfile](../Caddyfile) (automatic HTTPS).

---

## 3. Hierarchical Categories, Sub-Categories & Sales Analytics
- **Category Management** ([CategoryFeatures.cs](../src/BillMate.Application/Features/Categories/CategoryFeatures.cs)):
  - `GET/POST/PUT/DELETE /api/v1/categories` supporting parent-child hierarchies (e.g., `Honda → Activa 6G`, `Bajaj → Pulsar 150`).
  - Filtering by a parent category in `SearchProductsQuery` automatically includes all descendant sub-categories ([ProductFeatures.cs](../src/BillMate.Application/Features/Products/ProductFeatures.cs)).
- **Category Sales Analytics** ([ReportFeatures.cs](../src/BillMate.Application/Features/Reports/ReportFeatures.cs)):
  - `GET /api/v1/reports/category-sales` ranks categories/sub-categories by units sold, gross sales, estimated cost, and profit margin (excluding non-sale Quotations/Proformas).
- **MAUI UI**:
  - 2-level Category & Sub-Category pickers/filters in [PosPage.xaml](../src/BillMate.App/Views/PosPage.xaml) and [InventoryPage.xaml](../src/BillMate.App/Views/InventoryPage.xaml) (+ Category creation modal), and **Category Sales** tab in [ReportsPage.xaml](../src/BillMate.App/Views/ReportsPage.xaml).

---

## 4. Vendor Purchasing, Payables & AI/OCR Bill Auto-Scan
- **Vendor Purchasing & Full/Partial Payments** ([CustomerAndSupplierFeatures.cs](../src/BillMate.Application/Features/Parties/CustomerAndSupplierFeatures.cs)):
  - `GET/POST /api/v1/suppliers`, `GET /api/v1/suppliers/{id}/ledger`, `POST /api/v1/suppliers/{id}/payments`.
  - `GET/POST /api/v1/purchase-orders`, `POST /api/v1/purchase-orders/{id}/receive` (supports Full, Partial, or Credit payment on receipt; keeps `Product.PurchasePrice` manual).
  - `POST/GET /api/v1/purchase-orders/{id}/bill-document` for uploading and viewing vendor bill PDFs/images.
- **Hybrid AI / OCR Purchase Bill Auto-Scan** ([HybridBillOcrExtractor.cs](../src/BillMate.Infrastructure/Ocr/HybridBillOcrExtractor.cs), [ScanPurchaseBillFeature.cs](../src/BillMate.Application/Features/Parties/ScanPurchaseBillFeature.cs)):
  - `POST /api/v1/purchase-orders/scan-bill` uses **Gemini Flash Vision** (when `Ocr:GeminiApiKey` is configured) and falls back to **100% free `PdfPig`** for digital PDFs.
  - Automatically matches vendors and products; unmatched items are flagged in [PurchasesPage.xaml](../src/BillMate.App/Views/PurchasesPage.xaml) with a Product Picker to map or a **`+ Create`** button to quick-create.
- **MAUI UI**: Dedicated [PurchasesPage.xaml](../src/BillMate.App/Views/PurchasesPage.xaml) + **Vendor Payables** tab and settlement modal in [KhataPage.xaml](../src/BillMate.App/Views/KhataPage.xaml).

---

## 5. In-App PDF/Receipt Viewer & Competitive Features
- **In-App PDF & Bill Viewer** ([PdfViewerPage.xaml](../src/BillMate.App/Views/PdfViewerPage.xaml), [MauiPdfViewerService.cs](../src/BillMate.App/Services/MauiPdfViewerService.cs)):
  - Replaces external browser launching across **POS**, **Invoices**, and **Purchases**.
  - Provides in-app PDF/Image preview with **Print**, **Save PDF** (to Downloads), and **Send on WhatsApp** (shares the PDF file via OS share sheet + optional WhatsApp message/UPI link).
- **Dead-Stock & Slow-Moving Report**:
  - `GET /api/v1/reports/dead-stock?days=60` + **Dead Stock** tab in [ReportsPage.xaml](../src/BillMate.App/Views/ReportsPage.xaml).
- **1-Click Quotation → Tax Invoice Conversion**:
  - `POST /api/v1/invoices/{id}/convert-to-invoice` + button in [InvoicesPage.xaml](../src/BillMate.App/Views/InvoicesPage.xaml).
- **WhatsApp Invoice Sharing**:
  - **Share on WhatsApp** action in [InvoicesPage.xaml](../src/BillMate.App/Views/InvoicesPage.xaml) and [PosPage.xaml](../src/BillMate.App/Views/PosPage.xaml).
