package com.altheqa.app;

import android.app.Activity;
import android.content.ContentValues;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.net.ConnectivityManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.provider.ContactsContract;
import android.provider.MediaStore;
import org.json.JSONObject;
import org.json.JSONArray;
import android.content.ClipData;
import java.util.ArrayList;
import android.util.Base64;
import android.view.ViewGroup;
import android.webkit.*;
import android.widget.FrameLayout;
import android.widget.Toast;

import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;

public class MainActivity extends Activity {
    private WebView wv;
    private ValueCallback<Uri[]> fileCb;
    private String host;
    private boolean offline = false;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private static final int REQ_FILE = 11;
    private static final int REQ_CAM = 31;
    private static final int REQ_GEO = 32;
    private static final int REQ_NTF = 33;
    private boolean ntfAsked = false;
    private PermissionRequest camReq;
    private String geoOrigin;
    private GeolocationPermissions.Callback geoCb;
    private boolean has(String p) { return Build.VERSION.SDK_INT < 23 || checkSelfPermission(p) == android.content.pm.PackageManager.PERMISSION_GRANTED; }
    private void grantAllowed(PermissionRequest req) {
        java.util.List<String> ok = new java.util.ArrayList<>();
        for (String r : req.getResources()) {
            if (PermissionRequest.RESOURCE_VIDEO_CAPTURE.equals(r) && has(android.Manifest.permission.CAMERA)) ok.add(r);
            if (PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(r) && has(android.Manifest.permission.RECORD_AUDIO)) ok.add(r);
        }
        if (ok.isEmpty()) req.deny(); else req.grant(ok.toArray(new String[0]));
    }
    private static final int REQ_CONTACT = 12;

    private static final String JS =
        "(function(){if(window.__apk)return;window.__apk=1;"
      + "function b64(b){return new Promise(function(r,j){var f=new FileReader();f.onload=function(){r(String(f.result).split(',')[1]||'')};f.onerror=j;f.readAsDataURL(b)})}"
      + "navigator.canShare=function(){return true};"
      + "navigator.share=function(d){d=d||{};var fs=d.files||[];"
      + "if(fs.length>1&&Android.shareMany){return Promise.all(fs.map(b64)).then(function(xs){Android.shareMany(d.title||'',d.text||'',JSON.stringify(fs.map(function(f,i){return{n:f.name||('file'+i),m:f.type||'application/octet-stream',b:xs[i]}})))})}"
      + "if(fs.length){return b64(fs[0]).then(function(x){Android.share(d.title||'',d.text||'',fs[0].name||'file',fs[0].type||'application/octet-stream',x)})}"
      + "Android.share(d.title||'',[d.text,d.url].filter(Boolean).join('\\n'),'','','');return Promise.resolve()};"
      + "window.print=function(){Android.print()};"
      + "document.addEventListener('click',function(e){var a=e.target.closest&&e.target.closest('a[download]');if(!a)return;"
      + "var h=a.href;if(!h)return;e.preventDefault();e.stopPropagation();"
      + "fetch(h).then(function(r){return r.blob()}).then(function(b){return b64(b).then(function(x){Android.saveFile(a.getAttribute('download')||'file',b.type||'application/octet-stream',x)})});},true);"
      + "})();";

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        FrameLayout root = new FrameLayout(this);
        wv = new WebView(this);
        root.addView(wv, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(root);

        host = Uri.parse(BuildConfig.START_URL).getHost();
        WebSettings s = wv.getSettings();
        s.setGeolocationEnabled(true);
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(false);
        s.setMediaPlaybackRequiresUserGesture(true);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setCacheMode(WebSettings.LOAD_DEFAULT);
        s.setUserAgentString(s.getUserAgentString() + " AltheqaApp/1.0");
        CookieManager.getInstance().setAcceptCookie(true);
        wv.addJavascriptInterface(new Bridge(), "Android");

        wv.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                return handleUrl(r.getUrl());
            }
            @Override public void onPageStarted(WebView v, String url, Bitmap f) { v.evaluateJavascript(JS, null); }
            @Override public void onPageFinished(WebView v, String url) { v.evaluateJavascript(JS, null); }
            @Override public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) {
                if (r.isForMainFrame() && !offline) {
                    offline = true;
                    v.loadUrl("file:///android_asset/offline.html");
                }
            }
        });
        wv.setWebChromeClient(new WebChromeClient() {
            // camera / microphone: ask Android once when a feature needs it, then let the page use it
            @Override public void onPermissionRequest(final PermissionRequest req) {
                ui.post(() -> {
                    java.util.List<String> need = new java.util.ArrayList<>();
                    for (String r : req.getResources()) {
                        if (PermissionRequest.RESOURCE_VIDEO_CAPTURE.equals(r) && !has(android.Manifest.permission.CAMERA)) need.add(android.Manifest.permission.CAMERA);
                        if (PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(r) && !has(android.Manifest.permission.RECORD_AUDIO)) need.add(android.Manifest.permission.RECORD_AUDIO);
                    }
                    if (need.isEmpty()) { grantAllowed(req); return; }
                    if (camReq != null) camReq.deny();
                    camReq = req;
                    requestPermissions(need.toArray(new String[0]), REQ_CAM);
                });
            }
            @Override public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback cb) {
                if (has(android.Manifest.permission.ACCESS_FINE_LOCATION) || has(android.Manifest.permission.ACCESS_COARSE_LOCATION)) { cb.invoke(origin, true, false); return; }
                geoOrigin = origin; geoCb = cb;
                requestPermissions(new String[]{android.Manifest.permission.ACCESS_FINE_LOCATION, android.Manifest.permission.ACCESS_COARSE_LOCATION}, REQ_GEO);
            }
            @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
                if (fileCb != null) fileCb.onReceiveValue(null);
                fileCb = cb;
                try {
                    Intent pick = p.createIntent();
                    if (p.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE) pick.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                    startActivityForResult(pick, REQ_FILE);
                } catch (Exception e) { fileCb = null; return false; }
                return true;
            }
        });
        wv.setDownloadListener((url, ua, cd, mime, len) -> {
            try {
                DownloadManager_enqueue(url, ua, cd, mime);
            } catch (Exception e) { openExternal(Uri.parse(url)); }
        });
        if (b != null) wv.restoreState(b); else wv.loadUrl(BuildConfig.START_URL + nlinkHash(getIntent()));
    }

    /* 🔔 ضغطة على إشعار جوجل: بيفتح البرنامج على المكان المطلوب */
    private static String nlinkOf(Intent i) {
        if (i == null) return null;
        String l = i.getStringExtra("nlink");
        if (l != null && !l.isEmpty()) return l;
        Uri u = i.getData();
        if (u != null && "thiqa".equals(u.getScheme()) && "n".equals(u.getHost())) {
            String p = u.getPath();
            if (p != null && p.length() > 1) return p.substring(1);
        }
        return null;
    }
    private String nlinkHash(Intent i) {
        String l = nlinkOf(i);
        if (l == null || l.isEmpty()) return "";
        try { return "#n=" + java.net.URLEncoder.encode(l, "UTF-8"); } catch (Exception e) { return ""; }
    }
    @Override protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        String l = nlinkOf(i);
        if (l == null || l.isEmpty() || wv == null) return;
        wv.evaluateJavascript("(function(l){if(window.nfGo)nfGo(l);else location.hash='n='+encodeURIComponent(l)})(" + JSONObject.quote(l) + ")", null);
    }
    private Object pushCall(String m, Class<?>[] t, Object... a) {
        try { return Class.forName("com.altheqa.app.Push").getMethod(m, t).invoke(null, a); } catch (Throwable e) { return null; }
    }

    private void DownloadManager_enqueue(String url, String ua, String cd, String mime) {
        android.app.DownloadManager.Request rq = new android.app.DownloadManager.Request(Uri.parse(url));
        String name = URLUtil.guessFileName(url, cd, mime);
        rq.setMimeType(mime);
        rq.addRequestHeader("User-Agent", ua);
        rq.setNotificationVisibility(android.app.DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
        rq.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name);
        ((android.app.DownloadManager) getSystemService(DOWNLOAD_SERVICE)).enqueue(rq);
        toast("بدأ التنزيل…");
    }

    private boolean handleUrl(Uri u) {
        String sc = u.getScheme() == null ? "" : u.getScheme();
        if ((sc.equals("https") || sc.equals("http")) && host.equalsIgnoreCase(u.getHost())) return false;
        if (sc.equals("file") || sc.equals("blob") || sc.equals("data") || sc.equals("about")) return false;
        openExternal(u);
        return true;
    }

    private void openExternal(Uri u) {
        try {
            Intent i = u.getScheme() != null && u.getScheme().equals("intent")
                ? Intent.parseUri(u.toString(), Intent.URI_INTENT_SCHEME) : new Intent(Intent.ACTION_VIEW, u);
            i.addCategory(Intent.CATEGORY_BROWSABLE);
            i.setComponent(null);
            startActivity(i);
        } catch (Exception e) { toast("تعذر فتح الرابط"); }
    }

    private static final int REQ_LOCK = 13;
    private static final int BIO_OR_LOCK = 0x00FF | 0x8000; /* BIOMETRIC_WEAK | DEVICE_CREDENTIAL */

    private android.hardware.biometrics.BiometricPrompt.AuthenticationCallback bioCb() {
        return new android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
            @Override public void onAuthenticationSucceeded(android.hardware.biometrics.BiometricPrompt.AuthenticationResult r) { bioResult(true); }
            @Override public void onAuthenticationError(int code, CharSequence msg) { bioResult(false); }
        };
    }

    @SuppressWarnings("deprecation")
    private boolean hasFinger() {
        try {
            android.hardware.fingerprint.FingerprintManager fm =
                (android.hardware.fingerprint.FingerprintManager) getSystemService(FINGERPRINT_SERVICE);
            return fm != null && fm.isHardwareDetected() && fm.hasEnrolledFingerprints();
        } catch (Exception e) { return false; }
    }

    /* older phones: the phone's own lock screen (pattern / PIN) */
    @SuppressWarnings("deprecation")
    private void lockScreenAuth(String title) {
        try {
            android.app.KeyguardManager km = (android.app.KeyguardManager) getSystemService(KEYGUARD_SERVICE);
            Intent i = km == null ? null : km.createConfirmDeviceCredentialIntent(title, null);
            if (i == null) { bioResult(false); return; }
            startActivityForResult(i, REQ_LOCK);
        } catch (Exception e) { bioResult(false); }
    }

    private void bioResult(boolean ok) {
        ui.post(() -> wv.evaluateJavascript("window.__bio&&window.__bio(" + ok + ")", null));
    }

    private void toast(String t) { ui.post(() -> Toast.makeText(this, t, Toast.LENGTH_SHORT).show()); }

    private static String safeName(String n) {
        if (n == null || n.trim().isEmpty()) n = "file";
        return n.replaceAll("[\\\\/:*?\"<>|]", "_");
    }

    public class Bridge {
        // strong double buzz that also works on silent / with touch-haptics off
        @JavascriptInterface public boolean vibrate(int ms) {
            try {
                android.os.Vibrator v = (android.os.Vibrator) getSystemService(VIBRATOR_SERVICE);
                if (v == null || !v.hasVibrator()) return false;
                int d = Math.max(120, Math.min(ms, 600));
                long[] pat = new long[]{0, d, 90, d};
                if (Build.VERSION.SDK_INT >= 33) {
                    v.vibrate(android.os.VibrationEffect.createWaveform(pat, -1), android.os.VibrationAttributes.createForUsage(android.os.VibrationAttributes.USAGE_ALARM));
                } else if (Build.VERSION.SDK_INT >= 26) {
                    v.vibrate(android.os.VibrationEffect.createWaveform(pat, -1), new android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_ALARM).build());
                } else v.vibrate(pat, -1);
                return true;
            } catch (Exception e) { return false; }
        }
        /* 🕌 أوقات الصلاة: مواقيت 7 أيام لإشعار والبرنامج مسكّر (أول مرة بيطلب إذن الإشعارات) */
        @JavascriptInterface public void prAlarms(String json) {
            /* PrayerAlarm موجود بتطبيق المحاسبة بس، فمنناديه بالاسم */
            try { Class.forName("com.altheqa.app.PrayerAlarm").getMethod("save", android.content.Context.class, String.class).invoke(null, getApplicationContext(), json); } catch (Throwable e) { return; }
            if (Build.VERSION.SDK_INT >= 33 && json != null && json.length() > 2 && !has(android.Manifest.permission.POST_NOTIFICATIONS) && !ntfAsked) {
                ntfAsked = true;
                ui.post(() -> requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, REQ_NTF));
            }
        }
        /* 🔔 إشعارات جوجل: موجودة بتطبيق المحاسبة بس، فمنناديها بالاسم */
        @JavascriptInterface public boolean pushOk() {
            try { Class.forName("com.altheqa.app.Push"); return true; } catch (Throwable e) { return false; }
        }
        @JavascriptInterface public void pushSetup(String json) {
            pushCall("setup", new Class<?>[]{android.content.Context.class, String.class}, getApplicationContext(), json);
            if (Build.VERSION.SDK_INT >= 33 && !has(android.Manifest.permission.POST_NOTIFICATIONS) && !ntfAsked) {
                ntfAsked = true;
                ui.post(() -> requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, REQ_NTF));
            }
        }
        @JavascriptInterface public String pushToken() {
            Object r = pushCall("token", new Class<?>[]{android.content.Context.class}, getApplicationContext());
            return r == null ? "" : String.valueOf(r);
        }
        @JavascriptInterface public String pushErr() {
            Object r = pushCall("err", new Class<?>[]{android.content.Context.class}, getApplicationContext());
            return r == null ? "" : String.valueOf(r);
        }
        @JavascriptInterface public boolean pushAllowed() {
            return Build.VERSION.SDK_INT < 33 || has(android.Manifest.permission.POST_NOTIFICATIONS);
        }
        @JavascriptInterface public void retry() {
            ui.post(() -> { offline = false; wv.loadUrl(BuildConfig.START_URL); });
        }

        @JavascriptInterface public void pickContact() {
            ui.post(() -> {
                try {
                    Intent i = new Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI);
                    startActivityForResult(i, REQ_CONTACT);
                } catch (Exception e) { toast("تعذر فتح جهات الاتصال"); }
            });
        }

        /* fingerprint, face or iris (whatever the phone lets apps use); if none is set up, the phone's own screen lock (pattern / PIN) */
        @JavascriptInterface public boolean bioAvailable() {
            try {
                if (Build.VERSION.SDK_INT >= 30) {
                    android.hardware.biometrics.BiometricManager bm =
                        (android.hardware.biometrics.BiometricManager) getSystemService(BIOMETRIC_SERVICE);
                    return bm != null && bm.canAuthenticate(BIO_OR_LOCK) == android.hardware.biometrics.BiometricManager.BIOMETRIC_SUCCESS;
                }
                if (Build.VERSION.SDK_INT == 29) {
                    android.hardware.biometrics.BiometricManager bm =
                        (android.hardware.biometrics.BiometricManager) getSystemService(BIOMETRIC_SERVICE);
                    return (bm != null && bm.canAuthenticate() == android.hardware.biometrics.BiometricManager.BIOMETRIC_SUCCESS) || devSecure();
                }
                if (Build.VERSION.SDK_INT == 28) return hasFinger() || devSecure();
                return devSecure();
            } catch (Exception e) { return false; }
        }

        /* app version number, so the page can ask old installs to update */
        @SuppressWarnings("deprecation")
        @JavascriptInterface public int appVer() {
            try { return getPackageManager().getPackageInfo(getPackageName(), 0).versionCode; } catch (Exception e) { return 0; }
        }

        /* attendance: is location switched on, open its settings, and was the last fix from a fake-location app */
        @JavascriptInterface public boolean locOn() {
            try {
                android.location.LocationManager lm = (android.location.LocationManager) getSystemService(LOCATION_SERVICE);
                if (Build.VERSION.SDK_INT >= 28) return lm.isLocationEnabled();
                return lm.isProviderEnabled(android.location.LocationManager.GPS_PROVIDER) || lm.isProviderEnabled(android.location.LocationManager.NETWORK_PROVIDER);
            } catch (Exception e) { return true; }
        }
        @JavascriptInterface public void openLoc() {
            runOnUiThread(() -> { try { startActivity(new Intent(android.provider.Settings.ACTION_LOCATION_SOURCE_SETTINGS)); } catch (Exception e) { } });
        }
        @JavascriptInterface public void openAppSet() {
            runOnUiThread(() -> { try { startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName()))); } catch (Exception e) { } });
        }
        @SuppressWarnings({"deprecation", "MissingPermission"})
        @JavascriptInterface public String locMock() {
            try {
                if (!has(android.Manifest.permission.ACCESS_FINE_LOCATION) && !has(android.Manifest.permission.ACCESS_COARSE_LOCATION)) return "";
                android.location.LocationManager lm = (android.location.LocationManager) getSystemService(LOCATION_SERVICE);
                android.location.Location best = null;
                for (String pr : lm.getProviders(true)) {
                    android.location.Location l = lm.getLastKnownLocation(pr);
                    if (l != null && (best == null || l.getTime() > best.getTime())) best = l;
                }
                if (best == null || System.currentTimeMillis() - best.getTime() > 180000) return "";
                boolean mock = Build.VERSION.SDK_INT >= 31 ? best.isMock() : best.isFromMockProvider();
                return mock ? "1" : "0";
            } catch (Exception e) { return ""; }
        }

        /* attendance without internet: time since the phone started (the user cannot change it, unlike the clock) + boot number, so a restart is detected */
        @JavascriptInterface public String clock() {
            int boot = -1;
            try { if (Build.VERSION.SDK_INT >= 24) boot = android.provider.Settings.Global.getInt(getContentResolver(), android.provider.Settings.Global.BOOT_COUNT, -1); } catch (Exception e) { boot = -1; }
            return android.os.SystemClock.elapsedRealtime() + "," + boot;
        }

        /* is there any screen lock on the phone at all (pattern, PIN, password, fingerprint, face) */
        @JavascriptInterface public boolean devSecure() {
            try {
                android.app.KeyguardManager km = (android.app.KeyguardManager) getSystemService(KEYGUARD_SERVICE);
                return km != null && km.isDeviceSecure();
            } catch (Exception e) { return false; }
        }

        @JavascriptInterface public void bioAuth(String title) {
            ui.post(() -> {
                String t = title == null || title.isEmpty() ? getString(R.string.app_name) : title;
                try {
                    if (Build.VERSION.SDK_INT >= 29) {
                        android.hardware.biometrics.BiometricPrompt.Builder b =
                            new android.hardware.biometrics.BiometricPrompt.Builder(MainActivity.this).setTitle(t);
                        if (Build.VERSION.SDK_INT >= 30) b.setAllowedAuthenticators(BIO_OR_LOCK);
                        else b.setDeviceCredentialAllowed(true);
                        b.build().authenticate(new android.os.CancellationSignal(), getMainExecutor(), bioCb());
                        return;
                    }
                    if (Build.VERSION.SDK_INT == 28 && hasFinger()) {
                        new android.hardware.biometrics.BiometricPrompt.Builder(MainActivity.this)
                            .setTitle(t)
                            .setNegativeButton("إلغاء", getMainExecutor(), (d, w) -> bioResult(false))
                            .build()
                            .authenticate(new android.os.CancellationSignal(), getMainExecutor(), bioCb());
                        return;
                    }
                    lockScreenAuth(t);
                } catch (Exception e) { bioResult(false); }
            });
        }

        @JavascriptInterface public void print() {
            ui.post(() -> {
                try {
                    PrintManager pm = (PrintManager) getSystemService(PRINT_SERVICE);
                    String job = getString(R.string.app_name);
                    pm.print(job, wv.createPrintDocumentAdapter(job), new PrintAttributes.Builder().build());
                } catch (Exception e) { toast("تعذرت الطباعة"); }
            });
        }

        @JavascriptInterface public void printImage(String name, String mime, String b64) {
            ui.post(() -> {
                try {
                    final String job = (name == null || name.isEmpty()) ? "Document" : name;
                    final WebView pv = new WebView(MainActivity.this);
                    pv.getSettings().setJavaScriptEnabled(false);
                    pv.setWebViewClient(new WebViewClient() {
                        @Override public void onPageFinished(WebView v, String url) {
                            try {
                                PrintManager pm = (PrintManager) getSystemService(PRINT_SERVICE);
                                PrintAttributes pa = new PrintAttributes.Builder()
                                        .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                                        .setMinMargins(PrintAttributes.Margins.NO_MARGINS).build();
                                pm.print(job, v.createPrintDocumentAdapter(job), pa);
                            } catch (Exception e) { toast("تعذرت الطباعة"); }
                        }
                    });
                    String html = "<html><head><meta name='viewport' content='width=device-width'><style>@page{margin:0}body{margin:0}img{width:100%;display:block}</style></head><body><img src='data:" + mime + ";base64," + b64 + "'></body></html>";
                    pv.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null);
                } catch (Exception e) { toast("تعذرت الطباعة"); }
            });
        }

        /* several ready pages (price bulletin, prep sheet...): each image on its own A4 sheet. b64s = base64 images joined by "," */
        @JavascriptInterface public void printImages(String name, String mime, String b64s) {
            ui.post(() -> {
                try {
                    final String job = (name == null || name.isEmpty()) ? "Document" : name;
                    final WebView pv = new WebView(MainActivity.this);
                    pv.getSettings().setJavaScriptEnabled(false);
                    pv.setWebViewClient(new WebViewClient() {
                        @Override public void onPageFinished(WebView v, String url) {
                            try {
                                PrintManager pm = (PrintManager) getSystemService(PRINT_SERVICE);
                                PrintAttributes pa = new PrintAttributes.Builder()
                                        .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                                        .setMinMargins(PrintAttributes.Margins.NO_MARGINS).build();
                                pm.print(job, v.createPrintDocumentAdapter(job), pa);
                            } catch (Exception e) { toast("تعذرت الطباعة"); }
                        }
                    });
                    StringBuilder h = new StringBuilder("<html><head><meta name='viewport' content='width=device-width'><style>@page{margin:0}body{margin:0}.p{height:100vh;overflow:hidden;page-break-after:always;break-after:page}.p:last-child{page-break-after:auto;break-after:auto}img{display:block;margin:0 auto;max-width:100%;max-height:100vh}</style></head><body>");
                    for (String b : (b64s == null ? "" : b64s).split(",")) {
                        if (b.isEmpty()) continue;
                        h.append("<div class='p'><img src='data:").append(mime).append(";base64,").append(b).append("'></div>");
                    }
                    h.append("</body></html>");
                    pv.loadDataWithBaseURL(null, h.toString(), "text/html", "UTF-8", null);
                } catch (Exception e) { toast("تعذرت الطباعة"); }
            });
        }

        @JavascriptInterface public void share(String title, String text, String name, String mime, String b64) {
            ui.post(() -> {
                try {
                    Intent i = new Intent(Intent.ACTION_SEND);
                    if (b64 != null && !b64.isEmpty()) {
                        File dir = new File(getCacheDir(), "shared"); dir.mkdirs();
                        File f = new File(dir, safeName(name));
                        try (FileOutputStream o = new FileOutputStream(f)) { o.write(Base64.decode(b64, Base64.DEFAULT)); }
                        Uri uri = FileProvider.getUriForFile(MainActivity.this, getPackageName() + ".fp", f);
                        i.setType(mime == null || mime.isEmpty() ? "*/*" : mime);
                        i.putExtra(Intent.EXTRA_STREAM, uri);
                        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    } else {
                        i.setType("text/plain");
                    }
                    if (text != null && !text.isEmpty()) i.putExtra(Intent.EXTRA_TEXT, text);
                    if (title != null && !title.isEmpty()) i.putExtra(Intent.EXTRA_SUBJECT, title);
                    startActivity(Intent.createChooser(i, "مشاركة"));
                } catch (Exception e) { toast("تعذرت المشاركة"); }
            });
        }

        @JavascriptInterface public void shareMany(String title, String text, String json) {
            ui.post(() -> {
                try {
                    JSONArray a = new JSONArray(json);
                    File dir = new File(getCacheDir(), "shared"); dir.mkdirs();
                    ArrayList<Uri> uris = new ArrayList<>();
                    String type = null;
                    ClipData clip = null;
                    for (int k = 0; k < a.length(); k++) {
                        JSONObject o = a.getJSONObject(k);
                        File f = new File(dir, safeName(o.optString("n", "file" + k)));
                        try (FileOutputStream out = new FileOutputStream(f)) { out.write(Base64.decode(o.optString("b", ""), Base64.DEFAULT)); }
                        Uri uri = FileProvider.getUriForFile(MainActivity.this, getPackageName() + ".fp", f);
                        uris.add(uri);
                        String m = o.optString("m", "*/*");
                        type = type == null ? m : (type.equals(m) ? type : (type.startsWith("image/") && m.startsWith("image/") ? "image/*" : "*/*"));
                        if (clip == null) clip = ClipData.newRawUri("", uri); else clip.addItem(new ClipData.Item(uri));
                    }
                    if (uris.isEmpty()) { toast("ما في ملفات"); return; }
                    Intent i = new Intent(uris.size() == 1 ? Intent.ACTION_SEND : Intent.ACTION_SEND_MULTIPLE);
                    i.setType(type == null ? "*/*" : type);
                    if (uris.size() == 1) i.putExtra(Intent.EXTRA_STREAM, uris.get(0)); else i.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris);
                    if (clip != null) i.setClipData(clip);
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    if (text != null && !text.isEmpty()) i.putExtra(Intent.EXTRA_TEXT, text);
                    if (title != null && !title.isEmpty()) i.putExtra(Intent.EXTRA_SUBJECT, title);
                    startActivity(Intent.createChooser(i, "مشاركة"));
                } catch (Exception e) { toast("تعذرت المشاركة"); }
            });
        }

        @JavascriptInterface public void sendToCompany(String number, String text, String name, String mime, String b64) {
            ui.post(() -> {
                String num = number == null ? "" : number.replaceAll("\\D", "");
                try {
                    File dir = new File(getCacheDir(), "shared"); dir.mkdirs();
                    File f = new File(dir, safeName(name));
                    try (FileOutputStream o = new FileOutputStream(f)) { o.write(Base64.decode(b64, Base64.DEFAULT)); }
                    Uri uri = FileProvider.getUriForFile(MainActivity.this, getPackageName() + ".fp", f);
                    String[] pkgs = {"com.whatsapp", "com.whatsapp.w4b"};
                    for (String pk : pkgs) {
                        try {
                            getPackageManager().getPackageInfo(pk, 0);
                            Intent i = new Intent(Intent.ACTION_SEND);
                            i.setType(mime);
                            i.setPackage(pk);
                            i.putExtra(Intent.EXTRA_STREAM, uri);
                            if (text != null && !text.isEmpty()) i.putExtra(Intent.EXTRA_TEXT, text);
                            i.putExtra("jid", num + "@s.whatsapp.net");
                            i.setClipData(android.content.ClipData.newRawUri("invoice", uri));
                            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                            grantUriPermission(pk, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                            if (text != null && !text.isEmpty()) try {
                                android.content.ClipboardManager cm = (android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                                cm.setPrimaryClip(android.content.ClipData.newPlainText("invoice", text));
                            } catch (Exception ignored) {}
                            Intent launch = getPackageManager().getLaunchIntentForPackage(pk);
                            if (launch != null) {
                                // start WhatsApp first so it is fully alive, then the share screen on top of it
                                startActivities(new Intent[]{launch, i});
                            } else {
                                startActivity(i);
                            }
                            return;
                        } catch (android.content.pm.PackageManager.NameNotFoundException ignored) {}
                    }
                    toast("واتساب غير مثبت. سيتم فتح المحادثة بالنص فقط");
                } catch (Exception e) { toast("تعذر فتح واتساب"); }
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/" + num + "?text=" + Uri.encode(text))));
                } catch (Exception ignored) {}
            });
        }

        /* big ZIP saved piece by piece straight into Downloads (no whole-file base64 in memory): zipOpen → zipAdd per file → zipClose */
        private java.util.zip.ZipOutputStream zOut; private Uri zUri; private File zFile; private String zName;
        @JavascriptInterface public synchronized boolean zipOpen(String name) {
            zipAbort();
            try {
                name = safeName(name); zName = name; OutputStream os;
                if (Build.VERSION.SDK_INT >= 29) {
                    ContentValues cv = new ContentValues();
                    cv.put(MediaStore.Downloads.DISPLAY_NAME, name);
                    cv.put(MediaStore.Downloads.MIME_TYPE, "application/zip");
                    zUri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
                    os = getContentResolver().openOutputStream(zUri);
                } else {
                    File dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS); dir.mkdirs();
                    zFile = new File(dir, name); os = new FileOutputStream(zFile);
                }
                zOut = new java.util.zip.ZipOutputStream(new java.io.BufferedOutputStream(os, 1 << 16));
                zOut.setLevel(java.util.zip.Deflater.NO_COMPRESSION);
                return true;
            } catch (Exception e) { zipAbort(); return false; }
        }
        @JavascriptInterface public synchronized boolean zipAdd(String entry, String b64) {
            if (zOut == null) return false;
            try {
                byte[] d = Base64.decode(b64, Base64.DEFAULT);
                zOut.putNextEntry(new java.util.zip.ZipEntry(entry.replace("\\", "_").replaceAll("^/+", "")));
                zOut.write(d); zOut.closeEntry();
                return true;
            } catch (Exception e) { return false; }
        }
        @JavascriptInterface public synchronized boolean zipClose() {
            if (zOut == null) return false;
            try { zOut.close(); zOut = null; toast("تم الحفظ في التنزيلات: " + zName); zUri = null; zFile = null; return true; }
            catch (Exception e) { zipAbort(); return false; }
        }
        @JavascriptInterface public synchronized void zipAbort() {
            try { if (zOut != null) zOut.close(); } catch (Exception ignored) {}
            zOut = null;
            try { if (zUri != null) getContentResolver().delete(zUri, null, null); } catch (Exception ignored) {}
            try { if (zFile != null) zFile.delete(); } catch (Exception ignored) {}
            zUri = null; zFile = null;
        }

        @JavascriptInterface public void saveFile(String name, String mime, String b64) {
            try {
                byte[] data = Base64.decode(b64, Base64.DEFAULT);
                name = safeName(name);
                Uri out;
                if (Build.VERSION.SDK_INT >= 29) {
                    ContentValues cv = new ContentValues();
                    cv.put(MediaStore.Downloads.DISPLAY_NAME, name);
                    cv.put(MediaStore.Downloads.MIME_TYPE, mime);
                    out = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
                    try (OutputStream o = getContentResolver().openOutputStream(out)) { o.write(data); }
                } else {
                    File dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS); dir.mkdirs();
                    File f = new File(dir, name);
                    try (FileOutputStream o = new FileOutputStream(f)) { o.write(data); }
                    out = FileProvider.getUriForFile(MainActivity.this, getPackageName() + ".fp", f);
                }
                final Uri fu = out; final String fm = mime;
                toast("تم الحفظ في التنزيلات: " + name);
                ui.post(() -> {
                    try {
                        Intent i = new Intent(Intent.ACTION_VIEW).setDataAndType(fu, fm).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                        startActivity(i);
                    } catch (Exception ignored) {}
                });
            } catch (Exception e) { toast("تعذر حفظ الملف"); }
        }
    }

    @Override public void onRequestPermissionsResult(int code, String[] perms, int[] res) {
        if (code == REQ_CAM && camReq != null) {
            PermissionRequest r = camReq; camReq = null;
            grantAllowed(r);
            boolean any = false; for (int x : res) if (x == android.content.pm.PackageManager.PERMISSION_GRANTED) any = true;
            if (!any) Toast.makeText(this, "بدون الإذن ما بتشتغل هالميزة. فيك تسمحله من إعدادات الموبايل ← التطبيقات ← الأذونات", Toast.LENGTH_LONG).show();
            return;
        }
        if (code == REQ_GEO && geoCb != null) {
            boolean ok = false; for (int x : res) if (x == android.content.pm.PackageManager.PERMISSION_GRANTED) ok = true;
            geoCb.invoke(geoOrigin, ok, false); geoCb = null; geoOrigin = null;
            return;
        }
        super.onRequestPermissionsResult(code, perms, res);
    }
    @Override protected void onActivityResult(int req, int res, Intent data) {
        if (req == REQ_LOCK) {
            bioResult(res == RESULT_OK);
        } else if (req == REQ_FILE && fileCb != null) {
            /* parseResult بيقرا ملف واحد بس: لما يختار كذا صورة سوا بيجوا بـ ClipData */
            Uri[] got = WebChromeClient.FileChooserParams.parseResult(res, data);
            ClipData many = res == RESULT_OK && data != null ? data.getClipData() : null;
            if (many != null && many.getItemCount() > 0) {
                ArrayList<Uri> us = new ArrayList<>();
                for (int k = 0; k < many.getItemCount(); k++) { Uri u = many.getItemAt(k).getUri(); if (u != null && !us.contains(u)) us.add(u); }
                if (!us.isEmpty()) got = us.toArray(new Uri[0]);
            }
            fileCb.onReceiveValue(got);
            fileCb = null;
        } else if (req == REQ_CONTACT) {
            if (res == RESULT_OK && data != null && data.getData() != null) {
                try (Cursor c = getContentResolver().query(data.getData(),
                        new String[]{ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER},
                        null, null, null)) {
                    if (c != null && c.moveToFirst()) {
                        String n = c.getString(0), p = c.getString(1);
                        wv.evaluateJavascript("window.__contact&&window.__contact(" + JSONObject.quote(n == null ? "" : n) + "," + JSONObject.quote(p == null ? "" : p) + ")", null);
                    }
                } catch (Exception e) { toast("تعذر قراءة جهة الاتصال"); }
            }
        } else super.onActivityResult(req, res, data);
    }

    @Override protected void onSaveInstanceState(Bundle b) { super.onSaveInstanceState(b); if (!offline) wv.saveState(b); }

    @Override public void onBackPressed() {
        if (!offline && wv.canGoBack()) wv.goBack(); else super.onBackPressed();
    }

    @Override protected void onPause() { super.onPause(); wv.onPause(); CookieManager.getInstance().flush(); }
    @Override protected void onResume() { super.onResume(); wv.onResume(); }
}
