// Monitory (析微) 原生内核。
// Flutter 通过 flutter_rust_bridge 调用 `api` 中的函数。

mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */

pub mod api;
pub mod hardware;
pub mod privs;
pub mod proc;
