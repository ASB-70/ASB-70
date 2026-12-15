-- فحص أسبوعي لأوقات الصلاة: كل سبت 9:30 الصبح بتوقيت سوريا (6:30 UTC)
-- الدالة acc-prayer-check بتقارن مواقيت البرنامج مع جدول «الأوائل» لحلب، وإذا في فرق أكتر من دقيقتين بتبعت تنبيه ntfy.
-- النتيجة بتنحفظ بـ acc_docs path = settings/prayercheck
select cron.schedule('acc-prayer-check', '30 6 * * 6', $$select net.http_post(url:='https://ecvzyptrpekgsouhgbdb.supabase.co/functions/v1/acc-prayer-check', headers:='{"Content-Type":"application/json","apikey":"sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt","Authorization":"Bearer sb_publishable_UpaManLT8I-L0lcQi53BaQ_Y52DzNpt"}'::jsonb, body:='{}'::jsonb, timeout_milliseconds:=30000)$$);
