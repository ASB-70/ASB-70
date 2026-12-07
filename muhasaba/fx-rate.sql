-- سعر الصرف التلقائي (2026-12-07) — مطبّق على القاعدة الحية، هالملف للتوثيق بس.
-- الدالة: supabase/functions/acc-fx-rate (Edge Function، بتقرا السر SPTODAY_API_KEY من Secrets).
-- بتكتب النتيجة بـ acc_docs path='settings/fxauto' col='settings'. البرنامج هو اللي بيطبّق السعر أو بيسأل.
-- كل دقيقة، 24 ساعة (بطلب سام 2026-12-07). الدالة ما بتكتب بالقاعدة إلا إذا شي تغيّر أو كل 30 دقيقة.
select cron.schedule('acc-fx-rate', '* * * * *', $$select net.http_post(
  url:='https://ecvzyptrpekgsouhgbdb.supabase.co/functions/v1/acc-fx-rate',
  headers:='{"Content-Type":"application/json","apikey":"sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt","Authorization":"Bearer sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt"}'::jsonb,
  body:='{}'::jsonb, timeout_milliseconds:=60000)$$);
-- لإيقافه: select cron.unschedule('acc-fx-rate');
