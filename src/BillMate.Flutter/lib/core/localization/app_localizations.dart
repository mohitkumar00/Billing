import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runtime English <-> Hindi localization without restarting the app.
class AppLocalizations {
  final Locale locale;

  const AppLocalizations(this.locale);

  bool get isHindi => locale.languageCode == 'hi';

  String tr(String key, [String? fallback]) {
    final lang = isHindi ? 'hi' : 'en';
    return _strings[lang]?[key] ?? _strings['en']?[key] ?? fallback ?? key;
  }

  static const Map<String, Map<String, String>> _strings = {
    'en': {
      // Navigation
      'nav_home': 'Home',
      'nav_pos': 'New Bill',
      'nav_invoices': 'Bills',
      'nav_khata': 'Khata',
      'nav_stock': 'Stock',
      'nav_purchases': 'Purchases',
      'nav_reports': 'Reports & GST',
      'nav_backup': 'Settings & Printer',
      'nav_more': 'More',
      'nav_switch_cashier': 'Switch Cashier',

      // Auth
      'auth_shop_title': 'Sign in to your Shop',
      'auth_shop_subtitle': 'Manage bills, udhaar & stock in one place',
      'auth_email_or_phone': 'Phone or Email',
      'auth_password': 'Password',
      'auth_sign_in': 'Sign In',
      'auth_advanced_server': 'Advanced: LAN Server / Shop Code',
      'auth_scan_lan_qr': 'Scan Shop LAN QR',
      'auth_shop_code': 'Shop Code',
      'auth_server_url': 'Server Address',
      'auth_pin_title': 'Enter Cashier PIN',
      'auth_pin_unlock': 'Unlock',
      'auth_shop_settings': 'Shop & Server Settings',

      // Dashboard
      'dash_new_bill': 'New Bill (F2)',
      'dash_receive_udhaar': 'Receive Udhaar',
      'dash_add_stock': 'Add Stock',
      'dash_todays_sales': "Today's Sales",
      'dash_udhaar_collect': 'Udhaar to Collect',
      'dash_low_stock': 'Low Stock Items',
      'dash_sync_backup': 'Sync & Backup',
      'dash_recent_bills': 'Recent Bills',
      'dash_empty_bills': 'No bills today yet — Tap "New Bill" to make your first sale',

      // POS
      'pos_search': 'Search item name or scan barcode... (F4)',
      'pos_customer': 'Customer Name or Phone (Optional)',
      'pos_hold': 'Hold (F8)',
      'pos_parked': 'Parked',
      'pos_clear': 'Clear',
      'pos_subtotal': 'Subtotal',
      'pos_tax': 'GST Tax',
      'pos_discount': 'Discount',
      'pos_grand_total': 'GRAND TOTAL',
      'pos_complete_sale': 'Save & Print Bill (F12)',
      'pos_pay_cash': 'Cash',
      'pos_pay_upi': 'UPI / QR',
      'pos_pay_card': 'Card',
      'pos_pay_credit': 'Udhaar',
      'pos_pay_split': 'Split',
      'pos_whatsapp': 'Send on WhatsApp',
      'pos_print': 'Print',
      'pos_view_pdf': 'View PDF',
      'pos_next_bill': 'Next Bill',
      'pos_checkout': 'Checkout',

      // Khata
      'khata_title': 'Khata & Udhaar Ledger',
      'khata_customers_tab': 'Customer Udhaar (To Collect)',
      'khata_vendors_tab': 'Vendor Payables (To Pay)',
      'khata_search': 'Search by name or phone...',
      'khata_total_due': 'Total Udhaar to Collect',
      'khata_customers_due': 'Customers with Due',
      'khata_receive': 'Receive',
      'khata_remind': 'Remind',
      'khata_confirm_received': 'Confirm Received',

      // Invoices
      'inv_title': 'All Bills & Quotations',
      'inv_search': 'Search by bill # or customer...',
      'inv_empty': 'No bills found for this filter',
      'inv_convert': 'Convert to Tax Bill',
      'inv_cancel': 'Cancel Bill',

      // Inventory
      'stock_title': 'Stock & Products',
      'stock_add_item': 'Add Item',
      'stock_import_excel': 'Import Excel',
      'stock_search': 'Search item, SKU, or scan barcode...',
      'stock_adjust': '± Stock',
      'stock_more_details': 'More Details (GST, Barcode, MRP, SKU, Low Stock)',

      // Purchases
      'po_title': 'Purchases & Vendor Bills',
      'po_new': 'New Purchase Bill',
      'po_scan_bill': 'Auto-Scan Bill',
      'po_receive_pay': 'Receive & Pay',

      // Reports
      'rep_title': 'Reports & GST',
      'rep_daybook': 'Daily Cash (Day Book)',
      'rep_gstr1': 'GST Sales (GSTR-1)',
      'rep_gstr3b': 'Tax Slabs (GSTR-3B)',
      'rep_expenses': 'Expenses',
      'rep_categories': 'Top Categories',
      'rep_dead_stock': 'Slow / Dead Stock',

      // Common
      'sync_synced': 'Synced',
      'sync_offline': 'Offline',
      'sync_disconnected': 'Server Disconnected',
      'retry': 'Retry',
    },
    'hi': {
      // Navigation
      'nav_home': 'होम',
      'nav_pos': 'नया बिल',
      'nav_invoices': 'सभी बिल',
      'nav_khata': 'खाता बही',
      'nav_stock': 'स्टॉक',
      'nav_purchases': 'खरीद (Purchase)',
      'nav_reports': 'रिपोर्ट व जीएसटी',
      'nav_backup': 'सेटिंग्स व प्रिंटर',
      'nav_more': 'और देखें',
      'nav_switch_cashier': 'कैशियर बदलें',

      // Auth
      'auth_shop_title': 'अपनी दुकान में लॉगिन करें',
      'auth_shop_subtitle': 'बिल, उधार और स्टॉक एक ही जगह संभालें',
      'auth_email_or_phone': 'मोबाइल या ईमेल',
      'auth_password': 'पासवर्ड',
      'auth_sign_in': 'शुरू करें (Sign In)',
      'auth_advanced_server': 'एडवांस: LAN सर्वर / शॉप कोड',
      'auth_scan_lan_qr': 'दुकान LAN QR स्कैन करें',
      'auth_shop_code': 'शॉप कोड',
      'auth_server_url': 'सर्वर पता (URL)',
      'auth_pin_title': 'कैशियर PIN डालें',
      'auth_pin_unlock': 'खोलें',
      'auth_shop_settings': 'दुकान व सर्वर सेटिंग्स',

      // Dashboard
      'dash_new_bill': 'नया बिल बनाएं (F2)',
      'dash_receive_udhaar': 'उधार जमा करें',
      'dash_add_stock': 'स्टॉक जोड़ें',
      'dash_todays_sales': 'आज की बिक्री',
      'dash_udhaar_collect': 'बाकी उधार (लेना है)',
      'dash_low_stock': 'कम स्टॉक आइटम',
      'dash_sync_backup': 'सिंक व बैकअप',
      'dash_recent_bills': 'हाल के बिल',
      'dash_empty_bills': 'आज अभी कोई बिल नहीं बना — पहला बिल बनाने के लिए "नया बिल" दबाएं',

      // POS
      'pos_search': 'सामान खोजें या बारकोड स्कैन करें... (F4)',
      'pos_customer': 'ग्राहक का नाम या फोन (वैकल्पिक)',
      'pos_hold': 'रोकें (F8)',
      'pos_parked': 'रोके गए',
      'pos_clear': 'खाली करें',
      'pos_subtotal': 'उप-योग',
      'pos_tax': 'जीएसटी टैक्स',
      'pos_discount': 'छूट',
      'pos_grand_total': 'कुल राशि',
      'pos_complete_sale': 'बिल सेव व प्रिंट करें (F12)',
      'pos_pay_cash': 'नकद',
      'pos_pay_upi': 'यूपीआई / QR',
      'pos_pay_card': 'कार्ड',
      'pos_pay_credit': 'उधार',
      'pos_pay_split': 'स्प्लिट',
      'pos_whatsapp': 'व्हाट्सएप पर भेजें',
      'pos_print': 'प्रिंट करें',
      'pos_view_pdf': 'PDF देखें',
      'pos_next_bill': 'अगला बिल',
      'pos_checkout': 'बिल बनाएं',

      // Khata
      'khata_title': 'ग्राहक व व्यापारी खाता बही',
      'khata_customers_tab': 'ग्राहक उधार (लेना है)',
      'khata_vendors_tab': 'व्यापारी बकाया (देना है)',
      'khata_search': 'नाम या फोन नंबर से खोजें...',
      'khata_total_due': 'कुल बाकी उधार',
      'khata_customers_due': 'बकाया ग्राहक',
      'khata_receive': 'जमा करें',
      'khata_remind': 'रिमाइंडर',
      'khata_confirm_received': 'भुगतान सेव करें',

      // Invoices
      'inv_title': 'सभी बिल और कोटेशन',
      'inv_search': 'बिल नंबर या ग्राहक का नाम खोजें...',
      'inv_empty': 'इस फ़िल्टर में कोई बिल नहीं मिला',
      'inv_convert': 'टैक्स बिल में बदलें',
      'inv_cancel': 'बिल रद्द करें',

      // Inventory
      'stock_title': 'स्टॉक व सामान',
      'stock_add_item': 'नया सामान जोड़ें',
      'stock_import_excel': 'एक्सेल से जोड़ें',
      'stock_search': 'सामान, SKU या बारकोड खोजें...',
      'stock_adjust': '± स्टॉक',
      'stock_more_details': 'और जानकारी (GST, बारकोड, MRP, SKU, कम स्टॉक)',

      // Purchases
      'po_title': 'खरीद व सप्लायर बिल',
      'po_new': 'नया खरीद बिल',
      'po_scan_bill': 'बिल ऑटो-स्कैन',
      'po_receive_pay': 'स्टॉक लें व भुगतान करें',

      // Reports
      'rep_title': 'रिपोर्ट व जीएसटी',
      'rep_daybook': 'दैनिक कैश (Day Book)',
      'rep_gstr1': 'जीएसटी बिक्री (GSTR-1)',
      'rep_gstr3b': 'टैक्स सारांश (GSTR-3B)',
      'rep_expenses': 'खर्च (Expenses)',
      'rep_categories': 'टॉप श्रेणियाँ',
      'rep_dead_stock': 'धीमा / रुका स्टॉक',

      // Common
      'sync_synced': 'सिंक है',
      'sync_offline': 'ऑफलाइन',
      'sync_disconnected': 'सर्वर बंद है',
      'retry': 'पुनः प्रयास करें',
    },
  };
}

class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() => const Locale('en');

  void toggle() {
    state = state.languageCode == 'en' ? const Locale('hi') : const Locale('en');
  }

  void setLocale(Locale locale) => state = locale;
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(LocaleNotifier.new);
