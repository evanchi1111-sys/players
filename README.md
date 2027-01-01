# 選手資料庫（中龍鋼鐵）

單打賽、雙打賽、團體賽共用的選手資料庫：姓名、單位、頭銜與照片。只有主辦登入後才能瀏覽與編輯。

- 資料存在 Supabase 的 `people` 資料表（以姓名識別），照片放在 `people-photos` 儲存空間。
- 第一次使用前，請在 Supabase 的 SQL Editor 執行 `supabase/people.sql`。
- 三個比賽系統：`singles-tournament`、`DSC-table-tennis`、`team-lineup`。

## 專屬連結（只給同事看）

單打賽、雙打賽、團體賽、選手資料庫、英雄榜共用一條專屬連結（網址後面有 `#k=密鑰`）。沒有密鑰的人讀不到選手、比分與照片。

- **分享**：主辦登入後，按最上方導覽列的「🔗 分享連結」。連結外流時，在同一個視窗按「更換連結」。
- **程式**：`js/access.js`（四個網站放同一份檔案，要改請一起改）。
- **資料庫**：SQL 放在 [players](https://github.com/evanchi1111-sys/players) 的 `supabase/`。先執行 `view-key-1-add.sql`（只新增），新版網站上線、同事都換成新連結後，再執行 `view-key-2-close.sql` 關閉公開讀取；要恢復公開請執行 `view-key-rollback.sql`。
