-- سعر الصرف التلقائي (2026-12-07) — مطبّق على القاعدة الحية، هالملف للتوثيق بس.
-- الدالة: supabase/functions/acc-fx-rate (Edge Function، بتقرا السر SPTODAY_API_KEY من Secrets).
-- بتكتب النتيجة بـ acc_docs path='settings/fxauto' col='settings'. البرنامج هو اللي بيطبّق السعر أو بيسأل.
-- كل دقيقة، 24 ساعة (بطلب سام 2026-12-07). الدالة ما بتكتب بالقاعدة إلا إذا شي تغيّر أو كل 30 دقيقة.
select cron.schedule('acc-fx-rate', '* * * * *', $$select net.http_post(
  url:='https://ecvzyptrpekgsouhgbdb.supabase.co/functions/v1/acc-fx-rate',
  headers:='{"Content-Type":"application/json","apikey":"sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt","Authorization":"Bearer sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt"}'::jsonb,
  body:='{}'::jsonb, timeout_milliseconds:=60000)$$);
-- لإيقافه: select cron.unschedule('acc-fx-rate');

-- إشعار ntfy لما سعر LiraScope يتغيّر (2026-12-07). مطبّق على القاعدة؛ القناة (topic) سرّية ومحفوظة بالقاعدة بس، مو هون.
-- الدالة acc-fx-rate بتنادي public.acc_fx_notify(p_old, p_new, p_ask, p_note) عبر rpc بمفتاح الخدمة.
-- (من 2026-12-07 الدالة المستعملة acc_fx_notify2 وفيها سعر الشراء كمان؛ acc_fx_notify القديمة باقية بلا استعمال)
-- acc_fx_notify بتبني النص («💵 سعر الصرف: X (نزل/طلع Δ · %)» + «بدّه تأكيدك» إذا لازم) وبتبعته عبر public.acc_ntfy_send
-- (اللي بيسجّل بـ acc_ntfy_out، والإعادة التلقائية acc-ntfy-retry بتعيد إرسال اللي فشل).
-- الصلاحية: service_role بس.
