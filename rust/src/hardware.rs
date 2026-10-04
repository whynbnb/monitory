//! 硬件与系统信息采集（普通权限即可读到绝大部分）。

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct CpuInfo {
    pub model: String,
    pub hardware: String,
    pub cores_online: u32,
    pub cores_total: u32,
    /// 每个核心当前频率（kHz，0 表示不可读）
    pub freq_khz: Vec<i64>,
    /// 频率范围 (min, max) kHz
    pub freq_min_khz: i64,
    pub freq_max_khz: i64,
    pub governor: String,
    pub abi: String,
    /// 温度（摄氏度，0 表示不可读）
    pub temp_c: f32,
    /// 每个核心的使用率
    pub per_core_percent: Vec<f32>,
    pub load_1: f32,
    pub load_5: f32,
    pub load_15: f32,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct MemInfo {
    pub total_kb: i64,
    pub available_kb: i64,
    pub free_kb: i64,
    pub buffers_kb: i64,
    pub cached_kb: i64,
    pub swap_total_kb: i64,
    pub swap_free_kb: i64,
    pub swap_cached_kb: i64,
    pub zram_total_kb: i64,
    pub zram_free_kb: i64,
    pub used_kb: i64,
    pub used_percent: f32,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct StorageInfo {
    pub mount: String,
    pub fs_type: String,
    pub total_kb: i64,
    pub used_kb: i64,
    pub avail_kb: i64,
    pub used_percent: f32,
    pub is_removable: bool,
    pub is_encrypted: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct BatteryInfo {
    pub present: bool,
    pub status: String,
    pub health: String,
    pub capacity_percent: f32,
    pub temperature_c: f32,
    pub voltage_mv: i32,
    pub current_now_ma: i32,
    pub charge_counter_uah: i64,
    pub technology: String,
    /// 电池满容量 / 设计容量（uAh，0 表示不可读）
    pub charge_full_uah: i64,
    pub charge_full_design_uah: i64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct NetInterface {
    pub name: String,
    pub mac: String,
    pub operstate: String,
    pub speed_mbps: i64,
    pub rx_bytes: i64,
    pub tx_bytes: i64,
    pub rx_packets: i64,
    pub tx_packets: i64,
    pub ipv4: String,
    pub ipv6: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct DisplayInfo {
    pub width: i32,
    pub height: i32,
    pub density: f32,
    pub refresh_rate: f32,
    pub name: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SystemInfo {
    pub kernel: String,
    pub android_version: String,
    pub sdk: i32,
    pub build_id: String,
    pub fingerprint: String,
    pub board: String,
    pub brand: String,
    pub device: String,
    pub manufacturer: String,
    pub model: String,
    pub product: String,
    pub soc: String,
    pub abi: String,
    pub abi_list: Vec<String>,
    pub selinux: String,
    pub uptime_sec: f64,
    pub is_rooted: bool,
    pub bootloader: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct HardwareSnapshot {
    pub cpu: CpuInfo,
    pub mem: MemInfo,
    pub storages: Vec<StorageInfo>,
    pub battery: BatteryInfo,
    pub nets: Vec<NetInterface>,
    pub display: DisplayInfo,
    pub system: SystemInfo,
}

fn read_trim(path: &str) -> Option<String> {
    std::fs::read_to_string(path).ok().map(|s| s.trim().to_string())
}

fn first_existing(paths: &[&str]) -> Option<String> {
    for p in paths {
        if let Some(v) = read_trim(p) {
            if !v.is_empty() {
                return Some(v);
            }
        }
    }
    None
}

pub fn cpu_info() -> CpuInfo {
    let mut c = CpuInfo::default();
    c.model = first_existing(&[
        "/proc/device-tree/model",
        "/sys/firmware/devicetree/base/model",
    ])
    .unwrap_or_default();
    c.hardware = std::fs::read_to_string("/proc/cpuinfo")
        .ok()
        .and_then(|s| {
            s.lines()
                .find(|l| l.starts_with("Hardware"))
                .and_then(|l| l.split(':').nth(1))
                .map(|v| v.trim().to_string())
        })
        .unwrap_or_default();
    if c.model.is_empty() {
        c.model = c.hardware.clone();
    }
    c.abi = std::env::consts::ARCH.to_string();
    c.cores_total = std::thread::available_parallelism()
        .map(|n| n.get() as u32)
        .unwrap_or(1);
    c.cores_online = count_online_cpus();

    let mut freqs = Vec::new();
    for i in 0..c.cores_online.max(1) {
        let f = read_trim(&format!(
            "/sys/devices/system/cpu/cpu{i}/cpufreq/scaling_cur_freq"
        ))
        .and_then(|s| s.parse().ok())
        .unwrap_or(0);
        freqs.push(f);
    }
    c.freq_khz = freqs;
    c.freq_min_khz = read_trim("/sys/devices/system/cpu/cpu0/cpufreq/scaling_min_freq")
        .and_then(|s| s.parse().ok())
        .unwrap_or(0);
    c.freq_max_khz = read_trim("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq")
        .or_else(|| read_trim("/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq"))
        .and_then(|s| s.parse().ok())
        .unwrap_or(0);
    c.governor = read_trim("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor").unwrap_or_default();
    c.temp_c = read_cpu_temp();
    c.per_core_percent = Vec::new();
    if let Some(load) = read_trim("/proc/loadavg") {
        let p: Vec<&str> = load.split_whitespace().collect();
        c.load_1 = p.first().and_then(|s| s.parse().ok()).unwrap_or(0.0);
        c.load_5 = p.get(1).and_then(|s| s.parse().ok()).unwrap_or(0.0);
        c.load_15 = p.get(2).and_then(|s| s.parse().ok()).unwrap_or(0.0);
    }
    c
}

fn count_online_cpus() -> u32 {
    let mut n = 0u32;
    for i in 0..64 {
        if std::path::Path::new(&format!("/sys/devices/system/cpu/cpu{i}")).exists() {
            n += 1;
        } else {
            break;
        }
    }
    n.max(1)
}

fn read_cpu_temp() -> f32 {
    // 依次尝试常见 thermal zone
    for zone in 0..40 {
        let base = format!("/sys/class/thermal/thermal_zone{zone}");
        let Some(ty) = read_trim(&format!("{base}/type")) else {
            continue;
        };
        let ty_l = ty.to_lowercase();
        if ty_l.contains("cpu")
            || ty_l.contains("soc")
            || ty_l.contains("ap")
            || ty_l.contains("tsens")
        {
            if let Some(t) = read_trim(&format!("{base}/temp")).and_then(|s| s.parse::<f32>().ok()) {
                return if t > 1000.0 { t / 1000.0 } else { t };
            }
        }
    }
    // 退路：取任一有效 thermal zone
    for zone in 0..40 {
        let base = format!("/sys/class/thermal/thermal_zone{zone}");
        if let Some(t) = read_trim(&format!("{base}/temp")).and_then(|s| s.parse::<f32>().ok()) {
            return if t > 1000.0 { t / 1000.0 } else { t };
        }
    }
    0.0
}

/// 读取每核 CPU 时间 (busy, total)，共 N 项。
pub fn per_core_times() -> Vec<(u64, u64)> {
    let Ok(stat) = std::fs::read_to_string("/proc/stat") else {
        return vec![];
    };
    let mut out = Vec::new();
    for line in stat.lines() {
        if !line.starts_with("cpu") {
            continue;
        }
        let rest = line.get(3..).unwrap_or("");
        let rest = rest.trim_start();
        if rest.is_empty() || !rest.as_bytes()[0].is_ascii_digit() {
            continue;
        }
        let nums: Vec<u64> = rest.split_whitespace().filter_map(|s| s.parse().ok()).collect();
        if nums.len() < 4 {
            continue;
        }
        let idle = nums[3] + nums.get(4).copied().unwrap_or(0);
        let total: u64 = nums.iter().sum();
        out.push((total.saturating_sub(idle), total));
    }
    out
}

pub fn mem_info() -> MemInfo {
    let mut m = MemInfo::default();
    let Ok(txt) = std::fs::read_to_string("/proc/meminfo") else {
        return m;
    };
    let mut map = std::collections::HashMap::new();
    for line in txt.lines() {
        if let Some((k, v)) = line.split_once(':') {
            let kb: i64 = v
                .trim()
                .split_whitespace()
                .next()
                .and_then(|s| s.parse().ok())
                .unwrap_or(0);
            map.insert(k.to_string(), kb);
        }
    }
    let g = |k: &str| map.get(k).copied().unwrap_or(0);
    m.total_kb = g("MemTotal");
    m.available_kb = g("MemAvailable");
    m.free_kb = g("MemFree");
    m.buffers_kb = g("Buffers");
    m.cached_kb = g("Cached") + g("SReclaimable");
    m.swap_total_kb = g("SwapTotal");
    m.swap_free_kb = g("SwapFree");
    m.swap_cached_kb = g("SwapCached");
    m.zram_total_kb = g("ZramTotal");
    m.zram_free_kb = g("ZramFree");
    m.used_kb = m.total_kb.saturating_sub(m.available_kb);
    if m.total_kb > 0 {
        m.used_percent = (m.used_kb as f32 / m.total_kb as f32 * 1000.0).round() / 10.0;
    }
    m
}

pub fn storage_info() -> Vec<StorageInfo> {
    let mut out = Vec::new();
    let Ok(mounts) = std::fs::read_to_string("/proc/mounts") else {
        return out;
    };
    let mut seen = std::collections::HashSet::new();
    for line in mounts.lines() {
        let f: Vec<&str> = line.split_whitespace().collect();
        if f.len() < 3 {
            continue;
        }
        let (dev, mount, fstype) = (f[0], f[1], f[2]);
        if !(fstype == "ext4"
            || fstype == "f2fs"
            || fstype == "vfat"
            || fstype == "fuse"
            || fstype == "erofs")
        {
            continue;
        }
        // 仅关注用户可见/有意义的分区
        let meaningful = mount == "/data"
            || mount == "/"
            || mount.starts_with("/storage/")
            || mount.starts_with("/mnt/media_rw/")
            || mount.starts_with("/mnt/user/");
        if !meaningful || !seen.insert(mount.to_string()) {
            continue;
        }
        let (total, avail) = statvfs(mount);
        if total == 0 {
            continue;
        }
        let used = total.saturating_sub(avail);
        out.push(StorageInfo {
            mount: mount.to_string(),
            fs_type: fstype.to_string(),
            total_kb: total,
            used_kb: used,
            avail_kb: avail,
            used_percent: (used as f32 / total as f32 * 1000.0).round() / 10.0,
            is_removable: dev.starts_with("/dev/block/vold") || mount.starts_with("/storage/"),
            is_encrypted: fstype == "f2fs" || fstype == "ext4",
        });
    }
    out.sort_by(|a, b| b.total_kb.cmp(&a.total_kb));
    out
}

fn statvfs(path: &str) -> (i64, i64) {
    use std::ffi::CString;
    let Ok(cpath) = CString::new(path) else {
        return (0, 0);
    };
    unsafe {
        let mut st: libc::statvfs = std::mem::zeroed();
        if libc::statvfs(cpath.as_ptr(), &mut st) != 0 {
            return (0, 0);
        }
        let bsize = st.f_frsize as i64;
        (
            st.f_blocks as i64 * bsize / 1024,
            st.f_bavail as i64 * bsize / 1024,
        )
    }
}

pub fn battery_info() -> BatteryInfo {
    let mut b = BatteryInfo::default();
    let base = find_power_supply("battery").unwrap_or_else(|| "/sys/class/power_supply/battery".to_string());
    b.present = std::path::Path::new(&base).exists();
    if !b.present {
        return b;
    }
    b.status = read_trim(&format!("{base}/status")).unwrap_or_default();
    b.health = read_trim(&format!("{base}/health")).unwrap_or_default();
    b.capacity_percent = read_trim(&format!("{base}/capacity"))
        .and_then(|s| s.parse().ok())
        .unwrap_or(0.0);
    b.temperature_c = read_trim(&format!("{base}/temp"))
        .and_then(|s| s.parse::<f32>().ok())
        .map(|t| if t > 1000.0 { t / 10.0 } else { t })
        .unwrap_or(0.0);
    b.voltage_mv = read_trim(&format!("{base}/voltage_now"))
        .and_then(|s| s.parse::<i64>().ok())
        .map(|v| (v / 1000) as i32)
        .unwrap_or(0);
    b.current_now_ma = read_trim(&format!("{base}/current_now"))
        .and_then(|s| s.parse::<i64>().ok())
        .map(|v| (v / 1000) as i32)
        .unwrap_or(0);
    b.charge_counter_uah = read_trim(&format!("{base}/charge_counter"))
        .and_then(|s| s.parse().ok())
        .unwrap_or(0);
    b.technology = read_trim(&format!("{base}/technology")).unwrap_or_default();
    b.charge_full_uah = read_trim(&format!("{base}/charge_full"))
        .and_then(|s| s.parse().ok())
        .unwrap_or(0);
    b.charge_full_design_uah = read_trim(&format!("{base}/charge_full_design"))
        .and_then(|s| s.parse().ok())
        .unwrap_or(0);
    b
}

fn find_power_supply(kind: &str) -> Option<String> {
    let dir = std::fs::read_dir("/sys/class/power_supply").ok()?;
    for e in dir.flatten() {
        let name = e.file_name().to_string_lossy().to_string();
        let path = format!("/sys/class/power_supply/{name}");
        let ty = read_trim(&format!("{path}/type")).unwrap_or_default();
        if ty.eq_ignore_ascii_case(kind) {
            return Some(path);
        }
    }
    None
}

pub fn net_info() -> Vec<NetInterface> {
    let mut out = Vec::new();
    let Ok(dir) = std::fs::read_dir("/sys/class/net") else {
        return out;
    };
    let ip_map = read_ip_addrs();
    for e in dir.flatten() {
        let name = e.file_name().to_string_lossy().to_string();
        if name == "lo" {
            continue;
        }
        let base = format!("/sys/class/net/{name}");
        let operstate = read_trim(&format!("{base}/operstate")).unwrap_or_default();
        let (ipv4, ipv6) = ip_map.get(&name).cloned().unwrap_or_default();
        out.push(NetInterface {
            name: name.clone(),
            mac: read_trim(&format!("{base}/address")).unwrap_or_default(),
            operstate,
            speed_mbps: read_trim(&format!("{base}/speed"))
                .and_then(|s| s.parse().ok())
                .unwrap_or(0),
            rx_bytes: read_trim(&format!("{base}/statistics/rx_bytes"))
                .and_then(|s| s.parse().ok())
                .unwrap_or(0),
            tx_bytes: read_trim(&format!("{base}/statistics/tx_bytes"))
                .and_then(|s| s.parse().ok())
                .unwrap_or(0),
            rx_packets: read_trim(&format!("{base}/statistics/rx_packets"))
                .and_then(|s| s.parse().ok())
                .unwrap_or(0),
            tx_packets: read_trim(&format!("{base}/statistics/tx_packets"))
                .and_then(|s| s.parse().ok())
                .unwrap_or(0),
            ipv4,
            ipv6,
        });
    }
    out
}

fn read_ip_addrs() -> std::collections::HashMap<String, (String, String)> {
    let mut map: std::collections::HashMap<String, (String, String)> =
        std::collections::HashMap::new();
    // getifaddrs 拿到 IP
    unsafe {
        let mut ifap: *mut libc::ifaddrs = std::ptr::null_mut();
        if libc::getifaddrs(&mut ifap) != 0 {
            return map;
        }
        let mut cur = ifap;
        while !cur.is_null() {
            let ifa = &*cur;
            if !ifa.ifa_name.is_null() && !ifa.ifa_addr.is_null() {
                let name = std::ffi::CStr::from_ptr(ifa.ifa_name)
                    .to_string_lossy()
                    .to_string();
                let family = (*ifa.ifa_addr).sa_family as i32;
                let mut buf = [0u8; 1025];
                // getnameinfo 的宿主机长度参数在 Android 上为 usize，在其它平台为 socklen_t
                #[cfg(target_os = "android")]
                let hostlen = buf.len();
                #[cfg(not(target_os = "android"))]
                let hostlen = buf.len() as libc::socklen_t;
                if libc::getnameinfo(
                    ifa.ifa_addr,
                    sockaddr_len(ifa.ifa_addr),
                    buf.as_mut_ptr() as *mut libc::c_char,
                    hostlen,
                    std::ptr::null_mut(),
                    0,
                    libc::NI_NUMERICHOST,
                ) == 0
                {
                    let s = std::ffi::CStr::from_ptr(buf.as_ptr() as *const libc::c_char)
                        .to_string_lossy()
                        .to_string();
                    let e = map.entry(name).or_default();
                    if family == libc::AF_INET {
                        e.0 = s;
                    } else if family == libc::AF_INET6 {
                        e.1 = s;
                    }
                }
            }
            cur = ifa.ifa_next;
        }
        libc::freeifaddrs(ifap);
    }
    map
}

fn sockaddr_len(addr: *mut libc::sockaddr) -> libc::socklen_t {
    unsafe {
        match (*addr).sa_family as i32 {
            libc::AF_INET => std::mem::size_of::<libc::sockaddr_in>() as libc::socklen_t,
            libc::AF_INET6 => std::mem::size_of::<libc::sockaddr_in6>() as libc::socklen_t,
            _ => std::mem::size_of::<libc::sockaddr>() as libc::socklen_t,
        }
    }
}

pub fn uptime_sec() -> f64 {
    read_trim("/proc/uptime")
        .and_then(|s| s.split_whitespace().next().and_then(|v| v.parse().ok()))
        .unwrap_or(0.0)
}

pub fn is_rooted() -> bool {
    // su 可执行文件探测
    let paths = [
        "/system/bin/su",
        "/system/xbin/su",
        "/sbin/su",
        "/su/bin/su",
        "/magisk/.core/bin/su",
    ];
    if paths.iter().any(|p| std::path::Path::new(p).exists()) {
        return true;
    }
    // build tags
    if let Ok(tags) = std::fs::read_to_string("/system/build.prop") {
        if tags.contains("ro.build.type=eng") || tags.contains("ro.debuggable=1") {
            return true;
        }
    }
    false
}

pub fn selinux_status() -> String {
    read_trim("/sys/fs/selinux/enforce")
        .map(|v| if v == "1" { "enforcing".into() } else { "permissive".to_string() })
        .unwrap_or_else(|| "unknown".to_string())
}
