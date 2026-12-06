# فهرست سرورهای VPN13

اپ اندروید این فایل را مستقیماً از شاخه `main` همین مخزن GitHub دریافت می‌کند. اپ ادمین و بک‌اند جداگانه برای مدیریت این فهرست استفاده نمی‌شوند.

## افزودن یا ویرایش سرور

فایل `config/servers.json` را در GitHub باز کن و در آرایه `servers` برای هر سرور یک شیء قرار بده:

- `id`: شناسه عددی یکتا
- `name`: نامی که در اپ نمایش داده می‌شود
- `description`: توضیح اختیاری، مانند پروتکل یا کشور
- `config`: لینک کامل اتصال، پروفایل سازگار با مبدل Xray، یا متن کامل فایل AmneziaWG با بخش‌های `[Interface]` و `[Peer]`

نمونه:

```json
{
  "version": 1,
  "servers": [
    {
      "id": 1,
      "name": "سوئد",
      "description": "VLESS Reality",
      "config": "vless://UUID@SERVER:PORT?encryption=none&security=reality&sni=example.com&fp=chrome&pbk=PUBLIC_KEY&sid=SHORT_ID&type=tcp#Sweden"
    },
    {
      "id": 2,
      "name": "آلمان",
      "description": "VMess",
      "config": "vmess://BASE64_CONFIGURATION"
    }
  ]
}
```

نکات:
- پس از ویرایش، تغییرات را در شاخه `main` با Commit ذخیره کن.
- اپ هنگام بازشدن، فهرست را از GitHub دریافت می‌کند؛ دکمه «به‌روزرسانی فهرست سرورها» نیز دریافت مجدد را انجام می‌دهد.
- برای تغییر فهرست یا مشخصات سرورها، ساخت APK جدید لازم نیست.
- بین اشیای سرورها ویرگول بگذار، اما بعد از آخرین شیء ویرگول نگذار.
- همه کلیدها و مقادیر متنی باید داخل دابل‌کوتیشن باشند.
- مقدار `id` هر سرور باید با بقیه متفاوت باشد.
- موتور اجرایی برنامه فقط Xray-core است. قالب‌های ورودی پشتیبانی‌شده به پیکربندی Xray تبدیل می‌شوند؛ sing-box به‌عنوان موتور اجرا نمی‌شود.

## وارد کردن AmneziaWG

متن کامل فایل `.conf` را داخل مقدار متنی `config` قرار بده و شکست خط‌ها را در JSON به صورت `\n` بنویس. نمونهٔ ساختار (با کلیدهای جایگزین‌شده):

```json
{
  "id": 3,
  "name": "AmneziaWG",
  "description": "AmneziaWG / WireGuard-compatible",
  "config": "[Interface]\nPrivateKey = YOUR_PRIVATE_KEY\nAddress = 10.0.0.2/32\nMTU = 1280\nS1 = 0\nS2 = 0\nS3 = 0\nS4 = 0\nH1 = 1\nH2 = 2\nH3 = 3\nH4 = 4\n[Peer]\nPublicKey = SERVER_PUBLIC_KEY\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = example.com:51820"
}
```

VPN13 از هستهٔ رسمی AmneziaWG (نسخهٔ Go userspace) استفاده می‌کند و آن را به رابط TUN همین سرویس VPN متصل می‌کند؛ بنابراین پارامترهای مبهم‌سازی فایل مانند Jc/Jmin/Jmax، S1-S4، H1-H4 و I1-I5 به هستهٔ AmneziaWG تحویل داده می‌شوند و با WireGuard معمولی جایگزین یا حذف نمی‌شوند.
## هشدار امنیتی

اگر مخزن عمومی باشد، تمام لینک‌ها و اطلاعات اتصال داخل این فایل برای همه قابل مشاهده‌اند. UUID، رمز عبور، کلید خصوصی یا لینک اشتراک محرمانه را در مخزن عمومی قرار نده.
