-- 專屬連結 2／2：關閉公開讀取
-- 執行前請確認：新版網站已上線，同事都能用新連結開啟。執行後沒有密鑰的人讀不到選手、比分和照片。
-- 不會刪除任何資料或照片。要恢復請執行 view-key-rollback.sql。
-- settings、sg_settings、tl_settings 只有比賽名稱和賽制，維持公開（防止專案暫停的定期讀取會用到）。
select public.tt__close_public();
