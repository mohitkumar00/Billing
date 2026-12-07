using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BillMate.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddMultiTenantAndRls : Migration
    {
        private static readonly string[] TenantTables =
        [
            "roles", "role_permissions", "users", "refresh_tokens", "audit_logs",
            "tax_slabs", "hsn_sac_codes", "categories", "products", "product_variants", "product_batches",
            "customers", "suppliers",
            "invoices", "invoice_items", "payments", "credit_notes",
            "purchase_orders", "po_items", "stock_movements",
            "expense_categories", "expenses", "loyalty_transactions",
            "backup_logs", "app_settings", "devices", "sync_queue"
        ];

        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "shop_code",
                table: "businesses",
                type: "character varying(30)",
                maxLength: 30,
                nullable: false,
                defaultValue: "");

            migrationBuilder.Sql(
                "UPDATE businesses SET shop_code = 'SHOP-' || UPPER(SUBSTRING(REPLACE(id::text, '-', ''), 1, 6)) WHERE shop_code = '';");

            migrationBuilder.AddColumn<string>(
                name: "status",
                table: "businesses",
                type: "character varying(20)",
                maxLength: 20,
                nullable: false,
                defaultValue: "Active");

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "subscription_expires_at",
                table: "businesses",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_businesses_shop_code",
                table: "businesses",
                column: "shop_code",
                unique: true);

            foreach (var table in TenantTables)
            {
                migrationBuilder.Sql($"""
                    ALTER TABLE "{table}" ENABLE ROW LEVEL SECURITY;
                    ALTER TABLE "{table}" FORCE ROW LEVEL SECURITY;
                    CREATE POLICY tenant_isolation ON "{table}"
                    USING (
                        current_setting('app.bypass_rls', true) = 'true'
                        OR business_id = NULLIF(current_setting('app.current_business_id', true), '')::uuid
                    )
                    WITH CHECK (
                        current_setting('app.bypass_rls', true) = 'true'
                        OR business_id = NULLIF(current_setting('app.current_business_id', true), '')::uuid
                    );
                    """);
            }
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            foreach (var table in TenantTables)
            {
                migrationBuilder.Sql($"""
                    DROP POLICY IF EXISTS tenant_isolation ON "{table}";
                    ALTER TABLE "{table}" NO FORCE ROW LEVEL SECURITY;
                    ALTER TABLE "{table}" DISABLE ROW LEVEL SECURITY;
                    """);
            }

            migrationBuilder.DropIndex(
                name: "IX_businesses_shop_code",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "shop_code",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "status",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "subscription_expires_at",
                table: "businesses");
        }
    }
}
