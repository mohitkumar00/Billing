using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BillMate.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddSupplierPaymentsAndPoBalances : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<decimal>(
                name: "amount_due",
                table: "purchase_orders",
                type: "numeric(12,2)",
                precision: 12,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<decimal>(
                name: "amount_paid",
                table: "purchase_orders",
                type: "numeric(12,2)",
                precision: 12,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<string>(
                name: "payment_status",
                table: "purchase_orders",
                type: "character varying(20)",
                maxLength: 20,
                nullable: false,
                defaultValue: "Unpaid");

            migrationBuilder.CreateTable(
                name: "supplier_payments",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    supplier_id = table.Column<Guid>(type: "uuid", nullable: false),
                    purchase_order_id = table.Column<Guid>(type: "uuid", nullable: true),
                    payment_mode = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    amount = table.Column<decimal>(type: "numeric(12,2)", precision: 12, scale: 2, nullable: false),
                    paid_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    reference_number = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: true),
                    notes = table.Column<string>(type: "text", nullable: true),
                    recorded_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    business_id = table.Column<Guid>(type: "uuid", nullable: false),
                    is_deleted = table.Column<bool>(type: "boolean", nullable: false, defaultValue: false),
                    deleted_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "NOW()"),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "NOW()")
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_supplier_payments", x => x.id);
                    table.CheckConstraint("chk_supplier_payments_amount_pos", "amount > 0");
                    table.ForeignKey(
                        name: "FK_supplier_payments_purchase_orders_purchase_order_id",
                        column: x => x.purchase_order_id,
                        principalTable: "purchase_orders",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "FK_supplier_payments_suppliers_supplier_id",
                        column: x => x.supplier_id,
                        principalTable: "suppliers",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_supplier_payments_business_id_supplier_id_paid_at",
                table: "supplier_payments",
                columns: new[] { "business_id", "supplier_id", "paid_at" });

            migrationBuilder.CreateIndex(
                name: "IX_supplier_payments_purchase_order_id",
                table: "supplier_payments",
                column: "purchase_order_id");

            migrationBuilder.CreateIndex(
                name: "IX_supplier_payments_supplier_id",
                table: "supplier_payments",
                column: "supplier_id");

            migrationBuilder.Sql("""
                ALTER TABLE "supplier_payments" ENABLE ROW LEVEL SECURITY;
                ALTER TABLE "supplier_payments" FORCE ROW LEVEL SECURITY;
                CREATE POLICY tenant_isolation ON "supplier_payments"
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

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql("""
                DROP POLICY IF EXISTS tenant_isolation ON "supplier_payments";
                ALTER TABLE "supplier_payments" NO FORCE ROW LEVEL SECURITY;
                ALTER TABLE "supplier_payments" DISABLE ROW LEVEL SECURITY;
                """);

            migrationBuilder.DropTable(
                name: "supplier_payments");

            migrationBuilder.DropColumn(
                name: "amount_due",
                table: "purchase_orders");

            migrationBuilder.DropColumn(
                name: "amount_paid",
                table: "purchase_orders");

            migrationBuilder.DropColumn(
                name: "payment_status",
                table: "purchase_orders");
        }
    }
}
