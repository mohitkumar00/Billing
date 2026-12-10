using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BillMate.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddMultiBranchAndSubscriptionPayments : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "billing_cycle",
                table: "businesses",
                type: "character varying(20)",
                maxLength: 20,
                nullable: false,
                defaultValue: "Monthly");

            migrationBuilder.AddColumn<string>(
                name: "branch_label",
                table: "businesses",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "next_billing_date",
                table: "businesses",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "parent_business_id",
                table: "businesses",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "plan_name",
                table: "businesses",
                type: "character varying(80)",
                maxLength: 80,
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "subscription_amount",
                table: "businesses",
                type: "numeric(18,2)",
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.CreateTable(
                name: "subscription_payments",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    amount = table.Column<decimal>(type: "numeric(18,2)", nullable: false),
                    due_date = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    paid_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    payment_mode = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    reference_number = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: true),
                    period_start = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    period_end = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    notes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    business_id = table.Column<Guid>(type: "uuid", nullable: false),
                    is_deleted = table.Column<bool>(type: "boolean", nullable: false, defaultValue: false),
                    deleted_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "NOW()"),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "NOW()")
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_subscription_payments", x => x.id);
                    table.ForeignKey(
                        name: "FK_subscription_payments_businesses_business_id",
                        column: x => x.business_id,
                        principalTable: "businesses",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_businesses_parent_business_id",
                table: "businesses",
                column: "parent_business_id");

            migrationBuilder.CreateIndex(
                name: "IX_subscription_payments_business_id_due_date",
                table: "subscription_payments",
                columns: new[] { "business_id", "due_date" });

            migrationBuilder.CreateIndex(
                name: "IX_subscription_payments_status_due_date",
                table: "subscription_payments",
                columns: new[] { "status", "due_date" });

            migrationBuilder.AddForeignKey(
                name: "FK_businesses_businesses_parent_business_id",
                table: "businesses",
                column: "parent_business_id",
                principalTable: "businesses",
                principalColumn: "id",
                onDelete: ReferentialAction.Restrict);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_businesses_businesses_parent_business_id",
                table: "businesses");

            migrationBuilder.DropTable(
                name: "subscription_payments");

            migrationBuilder.DropIndex(
                name: "IX_businesses_parent_business_id",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "billing_cycle",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "branch_label",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "next_billing_date",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "parent_business_id",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "plan_name",
                table: "businesses");

            migrationBuilder.DropColumn(
                name: "subscription_amount",
                table: "businesses");
        }
    }
}
