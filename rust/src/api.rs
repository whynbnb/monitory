//! 暴露给 Dart 的 FFI 接口（flutter_rust_bridge）。

use crate::hardware::{self, DisplayInfo, HardwareSnapshot, MemInfo, SystemInfo};
use crate::proc::{self, ProcInfo};
use once_cell::sync::Lazy;
use std::sync::Mutex;

struct SharedState {
    prev_procs: Vec<ProcInfo>,
    prev_cpu: (u64, u64),
    prev_core: Vec<(u64, u64)>,
}

static STATE: Lazy<Mutex<SharedState>> = Lazy::new(|| {
    Mutex::new(SharedState {
        prev_procs: Vec::new(),
        prev_cpu: (0, 0),
        prev_core: Vec::new(),
    })
});

/// 一次进程采样结果。
#[derive(Debug, Clone, Default)]
pub struct ProcessSnapshot {
    pub timestamp_ms: i64,
    pub processes: Vec<ProcInfo>,
    pub overall_cpu_percent: f32,
    pub per_core_percent: Vec<f32>,
    pub total_count: u32,
    pub running_count: u32,
    pub ncpu: u32,
    pub mem: MemInfo,
}

#[derive(Debug, Clone, Default)]
pub struct KillResult {
    pub ok: bool,
    pub message: String,
}

fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// 采集一次进程列表，并基于上一次采样计算 CPU 使用率。
///
/// `elevated` 为提权通道（Shizuku/Dhizuku/adb）取得的进程表；传入时会与本地
/// `/proc` 结果合并，从而看到其它 uid 的进程。普通权限传 `None`。
pub fn scan_processes(elevated: Option<Vec<ProcInfo>>) -> ProcessSnapshot {
    let mut st = STATE.lock().unwrap();
    let (busy, total) = proc::cpu_snapshot();
    let core_now = hardware::per_core_times();

    let mut local = proc::list_processes();
    let total_delta = total.saturating_sub(st.prev_cpu.1);
    let busy_delta = busy.saturating_sub(st.prev_cpu.0);
    let ncpu = std::thread::available_parallelism()
        .map(|n| n.get() as u32)
        .unwrap_or(1)
        .max(1);

    proc::compute_cpu_percent(&st.prev_procs, &mut local, total_delta, ncpu);

    let processes = match elevated {
        Some(elev) => proc::merge_processes(elev, &local),
        None => local.clone(),
    };

    let mut per_core = Vec::new();
    for (i, (b, t)) in core_now.iter().enumerate() {
        let pb = st.prev_core.get(i).map(|x| x.0).unwrap_or(*b);
        let pt = st.prev_core.get(i).map(|x| x.1).unwrap_or(*t);
        let td = t.saturating_sub(pt);
        let bd = b.saturating_sub(pb);
        let pct = if td == 0 {
            0.0
        } else {
            (bd as f32 / td as f32 * 1000.0).round() / 10.0
        };
        per_core.push(pct.clamp(0.0, 100.0));
    }

    let overall = if total_delta == 0 {
        0.0
    } else {
        ((busy_delta as f32 / total_delta as f32) * 1000.0).round() / 10.0
    };

    let total_count = processes.len() as u32;
    let running_count = processes.iter().filter(|p| p.running).count() as u32;

    st.prev_procs = local;
    st.prev_cpu = (busy, total);
    st.prev_core = core_now;

    ProcessSnapshot {
        timestamp_ms: now_ms(),
        processes,
        overall_cpu_percent: overall.clamp(0.0, 100.0),
        per_core_percent: per_core,
        total_count,
        running_count,
        ncpu,
        mem: hardware::mem_info(),
    }
}

/// 采集硬件快照。`with_display` 在 Android 侧由 Kotlin 填充显示信息时使用。
pub fn hardware_snapshot() -> HardwareSnapshot {
    HardwareSnapshot {
        cpu: hardware::cpu_info(),
        mem: hardware::mem_info(),
        storages: hardware::storage_info(),
        battery: hardware::battery_info(),
        nets: hardware::net_info(),
        display: DisplayInfo::default(),
        system: system_info(),
    }
}

pub fn system_info() -> SystemInfo {
    let mut s = SystemInfo::default();
    s.kernel = uname_release();
    s.android_version = android_prop("ro.build.version.release");
    s.sdk = android_prop("ro.build.version.sdk").parse().unwrap_or(0);
    s.build_id = android_prop("ro.build.id");
    s.fingerprint = android_prop("ro.build.fingerprint");
    s.board = android_prop("ro.product.board");
    s.brand = android_prop("ro.product.brand");
    s.device = android_prop("ro.product.device");
    s.manufacturer = android_prop("ro.product.manufacturer");
    s.model = android_prop("ro.product.model");
    s.product = android_prop("ro.product.name");
    s.soc = android_prop("ro.soc.model");
    s.abi = std::env::consts::ARCH.to_string();
    s.abi_list = abi_list();
    s.selinux = hardware::selinux_status();
    s.uptime_sec = hardware::uptime_sec();
    s.is_rooted = hardware::is_rooted();
    s.bootloader = android_prop("ro.bootloader");
    s
}

fn abi_list() -> Vec<String> {
    std::fs::read_to_string("/proc/self/maps")
        .ok()
        .map(|_| vec![std::env::consts::ARCH.to_string()])
        .unwrap_or_else(|| vec![std::env::consts::ARCH.to_string()])
}

fn uname_release() -> String {
    unsafe {
        let mut uts: libc::utsname = std::mem::zeroed();
        if libc::uname(&mut uts) == 0 {
            let c = std::ffi::CStr::from_ptr(uts.release.as_ptr());
            return c.to_string_lossy().to_string();
        }
    }
    String::new()
}

/// 读取 Android property（通过 libc __system_property_get）。
fn android_prop(name: &str) -> String {
    #[cfg(target_os = "android")]
    {
        use std::ffi::CString;
        let Ok(cname) = CString::new(name) else {
            return String::new();
        };
        let mut buf = [0u8; 256];
        extern "C" {
            fn __system_property_get(name: *const libc::c_char, value: *mut libc::c_char) -> i32;
        }
        let n = unsafe {
            __system_property_get(cname.as_ptr() as *const libc::c_char, buf.as_mut_ptr() as *mut libc::c_char)
        };
        if n <= 0 {
            return String::new();
        }
        return unsafe { std::ffi::CStr::from_ptr(buf.as_ptr() as *const libc::c_char) }
            .to_string_lossy()
            .to_string();
    }
    #[cfg(not(target_os = "android"))]
    {
        // 桌面端（用于单元测试）：从环境变量或 build.prop 兜底
        std::env::var(format!("ANDROID_PROP_{name}")).unwrap_or_default()
    }
}

/// 解析提权通道返回的 `ps`/`top` 文本为进程列表，供 Dart 在获得 shell 输出后调用。
pub fn parse_process_table(text: String) -> Vec<ProcInfo> {
    proc::parse_process_table(&text)
}

/// 结束进程。signal 9 = SIGKILL, 15 = SIGTERM。
/// 普通权限仅可结束同 uid 进程；提权后由 Android 侧走 `am`/`kill` 通道。
pub fn kill_process(pid: i32, signal: i32) -> KillResult {
    if pid <= 1 {
        return KillResult {
            ok: false,
            message: "拒绝操作关键进程".into(),
        };
    }
    let sig = if signal == 0 { 9 } else { signal };
    let ret = unsafe { libc::kill(pid, sig) };
    if ret == 0 {
        KillResult {
            ok: true,
            message: format!("已向进程 {pid} 发送信号 {sig}"),
        }
    } else {
        let err = std::io::Error::last_os_error();
        KillResult {
            ok: false,
            message: format!("失败：{err}（可能需要提权）"),
        }
    }
}

/// 结束属于某 uid 的所有进程（提权通道使用）。
pub fn kill_uid(uid: i32, signal: i32) -> KillResult {
    let sig = if signal == 0 { 9 } else { signal };
    let procs = proc::list_processes();
    let mut killed = 0;
    let mut failed = 0;
    for p in procs.iter().filter(|p| p.uid == uid) {
        let ret = unsafe { libc::kill(p.pid, sig) };
        if ret == 0 {
            killed += 1;
        } else {
            failed += 1;
        }
    }
    KillResult {
        ok: failed == 0,
        message: format!("已结束 {killed} 个进程，失败 {failed} 个（uid={uid}）"),
    }
}

/// 读取单个进程的详细状态文本（类似 /proc/<pid>/status，提权后更完整）。
pub fn process_detail(pid: i32) -> String {
    let mut out = String::new();
    for name in ["status", "cmdline", "oom_score_adj"] {
        let path = format!("/proc/{pid}/{name}");
        if let Ok(mut s) = std::fs::read_to_string(&path) {
            if name == "cmdline" {
                s = s.replace('\0', " ");
            }
            out.push_str(&format!("===== {name} =====\n{s}\n"));
        }
    }
    if out.is_empty() {
        out = "无权限读取该进程详情".into();
    }
    out
}

/// 简单连通性/自检，供 UI 显示。
pub fn core_version() -> String {
    format!("monitory-core {} ({})", env!("CARGO_PKG_VERSION"), std::env::consts::ARCH)
}
