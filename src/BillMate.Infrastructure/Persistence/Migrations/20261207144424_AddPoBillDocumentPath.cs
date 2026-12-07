using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BillMate.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddPoBillDocumentPath : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "bill_document_path",
                table: "purchase_orders",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "bill_document_path",
                table: "purchase_orders");
        }
    }
}
