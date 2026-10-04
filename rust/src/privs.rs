//! 权限通道抽象。详细提权能力在 Android/Kotlin 侧实现（Shizuku / Dhizuku / adb），
//! Rust 侧负责声明能力模型并在“普通权限”下给出与提权一致的数据结构。

use serde::{Deserialize, Serialize};

/// 权限等级（数值越大能力越强）。
pub const LEVEL_NORMAL: i32 = 0;
pub const LEVEL_ADB: i32 = 1;
pub const LEVEL_SHIZUKU: i32 = 2;
pub const LEVEL_DHIZUKU: i32 = 3;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct PrivStatus {
    /// 当前生效的等级
    pub level: i32,
    /// 当前生效通道名：normal / adb / shizuku / dhizuku
    pub method: String,
    pub shizuku_installed: bool,
    pub shizuku_running: bool,
    pub shizuku_granted: bool,
    pub dhizuku_installed: bool,
    pub dhizuku_running: bool,
    pub adb_available: bool,
    pub root_available: bool,
    /// 说明文本（给 UI 展示）
    pub detail: String,
}

impl PrivStatus {
    pub fn has_elevation(&self) -> bool {
        self.level >= LEVEL_ADB
    }
}

/// 进程列表额外的提权信息（提权通道可读取到其它 uid 的进程）。
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ElevatedCapabilities {
    pub can_list_other_uids: bool,
    pub can_kill_other_uids: bool,
    pub can_read_proc_details: bool,
    pub can_manage_packages: bool,
    pub can_read_dumpsys: bool,
}
