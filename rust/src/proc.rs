//! 进程信息采集。
//!
//! 数据来源优先级：
//!   1. 普通权限：`/proc/<pid>/{stat,status,cmdline}`、`/proc/<pid>/fd`（仅自身）
//!   2. 提权（Shizuku/Dhizuku/adb）：`am`/`dumpsys`/`ps` 输出、`/proc` 的更高可见性
//!
//! 本模块只负责“解析与聚合”，具体权限由 [`crate::privs`] 提供。

use serde::{Deserialize, Serialize};
use std::collections::HashMap;

/// 单个进程的展示信息。
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ProcInfo {
    pub pid: i32,
    pub ppid: i32,
    pub uid: i32,
    /// 进程名（来自 /proc/<pid>/stat 的 comm）
    pub name: String,
    /// 完整命令行
    pub cmdline: String,
    /// 进程状态：R/S/D/Z/T/I
    pub state: String,
    /// 内核线程（cmdline 为空且 name 带 [] 或来自内核）
    pub kernel_thread: bool,
    /// 常驻内存 KB（VmRSS）
    pub rss_kb: i64,
    /// 虚拟内存 KB（VmSize）
    pub vsize_kb: i64,
    /// 用户 CPU 时间（jiffies 累计）
    pub utime: i64,
    /// 内核 CPU 时间（jiffies 累计）
    pub stime: i64,
    /// 线程数
    pub threads: i32,
    /// 优先级（priority）
    pub priority: i32,
    /// nice 值
    pub nice: i32,
    /// 进程组
    pub pgrp: i32,
    /// 会话 id
    pub session: i32,
    /// oom_adj / oom_score_adj
    pub oom_score_adj: i32,
    /// 前台/后台（基于 oom_score_adj 推断）
    pub oom_level: String,
    /// cgroup 路径（用于识别 app 的 uid 段）
    pub cgroup: String,
    /// 是否处于运行（state == R）
    pub running: bool,
    /// 进程启动时刻（自开机 jiffies，用于计算存活时间）
    pub starttime: i64,
    /// 采样时的 CPU 累计 jiffies，供增量计算使用
    pub cpu_total: i64,
    /// 由上层填充的 CPU 使用率（上次采样到今天）
    pub cpu_percent: f32,
    /// 是否为当前应用自身
    pub is_self: bool,
}

impl ProcInfo {
    fn parse_stat(pid: i32, stat: &str) -> Option<ProcInfo> {
        // 格式: pid (comm) state ppid pgrp session tty_nr tpgid flags
        //       minflt cminflt majflt cmajflt utime stime cutime cstime
        //       priority nice num_threads itrealvalue starttime ...
        let open = stat.find('(')?;
        let close = stat.rfind(')')?;
        if close <= open {
            return None;
        }
        let name = stat[open + 1..close].to_string();
        let rest: Vec<&str> = stat[close + 1..].split_whitespace().collect();
        if rest.len() < 22 {
            return None;
        }
        let get = |i: usize| -> i64 { rest.get(i).and_then(|s| s.parse().ok()).unwrap_or(0) };

        let state = rest[0].to_string();
        let utime = get(11);
        let stime = get(12);
        Some(ProcInfo {
            pid,
            name,
            state: state.clone(),
            running: state == "R",
            ppid: get(1) as i32,
            pgrp: get(2) as i32,
            session: get(3) as i32,
            utime,
            stime,
            priority: get(15) as i32,
            nice: get(16) as i32,
            threads: get(17) as i32,
            starttime: get(19),
            cpu_total: utime + stime,
            uid: -1,
            rss_kb: 0,
            vsize_kb: 0,
            oom_score_adj: 0,
            ..Default::default()
        })
    }

    fn apply_status(&mut self, status: &str) {
        for line in status.lines() {
            let Some((k, v)) = line.split_once(':') else { continue };
            let v = v.trim();
            match k {
                "Uid" => {
                    // Uid: real effective saved fs
                    self.uid = v
                        .split_whitespace()
                        .next()
                        .and_then(|s| s.parse().ok())
                        .unwrap_or(-1);
                }
                "VmRSS" => self.rss_kb = parse_kb(v),
                "VmSize" => self.vsize_kb = parse_kb(v),
                "Threads" => self.threads = v.parse().unwrap_or(self.threads),
                _ => {}
            }
        }
    }
}

fn parse_kb(v: &str) -> i64 {
    v.split_whitespace()
        .next()
        .and_then(|s| s.parse().ok())
        .unwrap_or(0)
}

/// 枚举所有可见进程。
pub fn list_processes() -> Vec<ProcInfo> {
    let mut result = Vec::new();
    let Ok(entries) = std::fs::read_dir("/proc") else {
        return result;
    };
    let self_pid = std::process::id() as i32;
    for e in entries.flatten() {
        let Some(pid) = e.file_name().to_str().and_then(|s| s.parse::<i32>().ok()) else {
            continue;
        };
        let base = format!("/proc/{pid}");
        let Ok(stat) = std::fs::read_to_string(format!("{base}/stat")) else {
            continue;
        };
        let Some(mut info) = ProcInfo::parse_stat(pid, &stat) else {
            continue;
        };
        info.is_self = pid == self_pid;

        if let Ok(status) = std::fs::read_to_string(format!("{base}/status")) {
            info.apply_status(&status);
        }
        if let Ok(cmd) = std::fs::read(format!("{base}/cmdline")) {
            info.cmdline = String::from_utf8_lossy(&cmd)
                .replace('\0', " ")
                .trim()
                .to_string();
            if info.cmdline.is_empty() {
                info.kernel_thread = true;
            }
        } else {
            info.kernel_thread = true;
        }
        if let Ok(oom) = std::fs::read_to_string(format!("{base}/oom_score_adj")) {
            info.oom_score_adj = oom.trim().parse().unwrap_or(0);
        }
        if let Ok(cg) = std::fs::read_to_string(format!("{base}/cgroup")) {
            info.cgroup = cg.lines().next().unwrap_or("").trim().to_string();
        }
        info.oom_level = oom_bucket(info.oom_score_adj).to_string();
        info.cpu_percent = 0.0;
        result.push(info);
    }
    result.sort_by_key(|p| p.pid);
    result
}

/// 根据 oom_score_adj 推断 Android 的后台/前台级别。
pub fn oom_bucket(adj: i32) -> &'static str {
    match adj {
        i if i <= -900 => "persistent",
        i if i <= -700 => "foreground",
        i if i <= -600 => "service",
        i if i <= -400 => "perceptible",
        i if i <= -200 => "cached",
        i if i <= 0 => "background",
        i if i <= 100 => "lowmem",
        _ => "unknown",
    }
}

/// 读取整机 CPU 时间（jiffies），用于计算总 CPU 使用率。
/// 返回 (busy, total)。
pub fn cpu_snapshot() -> (u64, u64) {
    let Ok(stat) = std::fs::read_to_string("/proc/stat") else {
        return (0, 0);
    };
    for line in stat.lines() {
        if let Some(rest) = line.strip_prefix("cpu ") {
            let nums: Vec<u64> = rest
                .split_whitespace()
                .filter_map(|s| s.parse().ok())
                .collect();
            if nums.len() < 4 {
                return (0, 0);
            }
            let idle = nums[3] + nums.get(4).copied().unwrap_or(0);
            let total: u64 = nums.iter().sum();
            return (total.saturating_sub(idle), total);
        }
    }
    (0, 0)
}

/// 计算两组进程快照之间的 CPU 使用率（归一化到 0..100 * 核心数）。
pub fn compute_cpu_percent(
    prev: &[ProcInfo],
    cur: &mut [ProcInfo],
    total_delta: u64,
    ncpu: u32,
) -> HashMap<i32, f32> {
    let mut map = HashMap::new();
    if total_delta == 0 {
        for p in cur.iter() {
            map.insert(p.pid, 0.0);
        }
        return map;
    }
    let prev_map: HashMap<i32, i64> = prev.iter().map(|p| (p.pid, p.cpu_total)).collect();
    for p in cur.iter_mut() {
        let before = prev_map.get(&p.pid).copied().unwrap_or(p.cpu_total);
        let delta = (p.cpu_total - before).max(0) as f32;
        let pct = (delta / total_delta as f32) * 100.0 * ncpu as f32;
        p.cpu_percent = (pct.clamp(0.0, 9999.0) * 10.0).round() / 10.0;
        map.insert(p.pid, p.cpu_percent);
    }
    map
}

/// 表头自适应解析 `ps` / `top` 的输出（Android toybox 及 BusyBox 均适用）。
///
/// 同时解析出 `%CPU`（若存在）并写入 `cpu_percent`。
pub fn parse_process_table(text: &str) -> Vec<ProcInfo> {
    let lines: Vec<&str> = text.lines().collect();
    let Some(hdr_idx) = lines.iter().position(|l| {
        let t = l.split_whitespace().collect::<Vec<_>>();
        t.contains(&"PID") && (t.contains(&"NAME") || t.contains(&"ARGS") || t.contains(&"CMD"))
    }) else {
        return vec![];
    };

    let hdr: Vec<&str> = lines[hdr_idx].split_whitespace().collect();
    let col = |names: &[&str]| -> Option<usize> {
        hdr.iter()
            .position(|h| names.iter().any(|n| h.eq_ignore_ascii_case(n)))
    };
    let i_pid = match col(&["PID"]) {
        Some(i) => i,
        None => return vec![],
    };
    let i_ppid = col(&["PPID"]);
    let i_uid = col(&["UID"]);
    let i_user = col(&["USER"]);
    let i_rss = col(&["RSS", "RES"]);
    let i_vsz = col(&["VSZ", "VSIZE", "VIRT"]);
    let i_stat = col(&["STAT", "S"]);
    let i_nice = col(&["NI"]);
    let i_pri = col(&["PRI", "PR"]);
    let i_cpu = col(&["%CPU", "CPU%"]);
    let i_name = col(&["NAME", "CMD"]);
    let i_args = col(&["ARGS", "COMMAND"]);
    let i_threads = col(&["TCNT", "THR", "THREADS"]);

    let mut out = Vec::new();
    for line in lines.iter().skip(hdr_idx + 1) {
        let t: Vec<&str> = line.split_whitespace().collect();
        if t.len() <= i_pid {
            continue;
        }
        let Some(pid) = t[i_pid].parse::<i32>().ok() else {
            continue;
        };
        let mut p = ProcInfo {
            pid,
            uid: -1,
            priority: -1,
            ..Default::default()
        };
        if let Some(i) = i_ppid {
            p.ppid = t.get(i).and_then(|s| s.parse().ok()).unwrap_or(0);
        }
        if let Some(i) = i_uid {
            p.uid = t.get(i).and_then(|s| s.parse().ok()).unwrap_or(-1);
        } else if let Some(i) = i_user {
            p.uid = parse_user(t.get(i).copied().unwrap_or(""));
        }
        if let Some(i) = i_rss {
            p.rss_kb = t.get(i).and_then(|s| parse_size_kb(s)).unwrap_or(0);
        }
        if let Some(i) = i_vsz {
            p.vsize_kb = t.get(i).and_then(|s| parse_size_kb(s)).unwrap_or(0);
        }
        if let Some(i) = i_stat {
            p.state = t
                .get(i)
                .map(|s| s.chars().next().unwrap_or('?').to_string())
                .unwrap_or_default();
            p.running = p.state == "R";
        }
        if let Some(i) = i_nice {
            p.nice = t.get(i).and_then(|s| s.parse().ok()).unwrap_or(0);
        }
        if let Some(i) = i_pri {
            p.priority = t.get(i).and_then(|s| s.parse().ok()).unwrap_or(-1);
        }
        if let Some(i) = i_cpu {
            p.cpu_percent = t
                .get(i)
                .and_then(|s| s.trim_end_matches('%').parse::<f32>().ok())
                .unwrap_or(0.0);
        }
        if let Some(i) = i_threads {
            p.threads = t.get(i).and_then(|s| s.parse().ok()).unwrap_or(0);
        }
        let name_idx = i_name.or(i_args);
        if let Some(i) = name_idx {
            p.name = t.get(i).copied().unwrap_or("").to_string();
        } else {
            p.name = format!("pid-{pid}");
        }
        if let Some(i) = i_args {
            if i > 0 {
                p.cmdline = t[i..].join(" ");
            }
        }
        if p.cmdline.is_empty() {
            p.cmdline = p.name.clone();
        }

        // 请求 TCNT/TID 时 toybox 会为每个线程输出一行，PID 与 NAME 都复用父进程，
        // 因此需要按 PID 合并：只保留首行，线程数优先取 TCNT，否则按行数累加。
        if let Some(existing) = out.iter_mut().find(|q: &&mut ProcInfo| q.pid == pid) {
            if i_threads.is_some() {
                existing.threads = existing.threads.max(p.threads);
            } else {
                existing.threads += 1;
            }
            if existing.cpu_percent <= 0.0 {
                existing.cpu_percent = p.cpu_percent;
            }
            if existing.rss_kb == 0 {
                existing.rss_kb = p.rss_kb;
            }
            continue;
        }
        // 无 TCNT 列且为单行进程时，至少视为 1 个线程
        if i_threads.is_none() && p.threads == 0 {
            p.threads = 1;
        }
        out.push(p);
    }
    out
}

fn parse_user(u: &str) -> i32 {
    let u = u.trim();
    if let Ok(n) = u.parse::<i32>() {
        return n;
    }
    match u {
        "root" => return 0,
        "system" => return 1000,
        "radio" => return 1001,
        "log" => return 1007,
        "shell" => return 2000,
        "nobody" => return 9999,
        _ => {}
    }
    // Android 的 USER 列形如 u0_a123 / u10_a45 / u0_s10 / u0_i20，
    // 其中 u<userId>_a<appId> 对应的真实 uid = userId * 100000 + 10000 + appId。
    if let Some(rest) = u.strip_prefix('u') {
        let mut parts = rest.splitn(2, '_');
        if let (Some(user_part), Some(kind_part)) = (parts.next(), parts.next()) {
            if let Ok(user_id) = user_part.parse::<i64>() {
                let mut ch = kind_part.chars();
                let kind = ch.next().unwrap_or('a');
                let digits: String = ch.collect();
                if let Ok(app_id) = digits.parse::<i64>() {
                    let base = match kind {
                        'a' => 10000, // 普通应用 uid 从 10000 起
                        _ => 0,       // s / i 等类型按原值
                    };
                    return (user_id * 100000 + base + app_id) as i32;
                }
            }
        }
    }
    -1
}

/// 解析 `1024` / `1.2M` / `3G` / `512K` 等为 KB。
fn parse_size_kb(s: &str) -> Option<i64> {
    let s = s.trim();
    if s.is_empty() || s == "0" {
        return Some(0);
    }
    let (num, unit) = match s.chars().last().unwrap() {
        'K' | 'k' => (&s[..s.len() - 1], 1.0),
        'M' | 'm' => (&s[..s.len() - 1], 1024.0),
        'G' | 'g' => (&s[..s.len() - 1], 1024.0 * 1024.0),
        _ => (s, 1.0),
    };
    let v: f64 = num.parse().ok()?;
    Some((v * unit) as i64)
}

/// 合并“提权来源”的进程列表与本地 /proc 列表：
/// 以提权来源为主，用本地数据补齐缺失字段；本地独有的进程也会并入（并集），
/// 避免提权解析失败或字段不兼容时列表为空。
pub fn merge_processes(mut elevated: Vec<ProcInfo>, local: &[ProcInfo]) -> Vec<ProcInfo> {
    let local_map: HashMap<i32, &ProcInfo> = local.iter().map(|p| (p.pid, p)).collect();
    let elevated_pids: std::collections::HashSet<i32> =
        elevated.iter().map(|p| p.pid).collect();
    for p in elevated.iter_mut() {
        if let Some(l) = local_map.get(&p.pid) {
            if p.uid < 0 {
                p.uid = l.uid;
            }
            if p.rss_kb == 0 {
                p.rss_kb = l.rss_kb;
            }
            if p.vsize_kb == 0 {
                p.vsize_kb = l.vsize_kb;
            }
            if (p.cmdline.is_empty() || p.cmdline == p.name) && !l.cmdline.is_empty() {
                p.cmdline = l.cmdline.clone();
            }
            if p.threads == 0 {
                p.threads = l.threads;
            }
            if p.cpu_percent <= 0.0 {
                p.cpu_percent = l.cpu_percent;
            }
            p.oom_score_adj = l.oom_score_adj;
            p.oom_level = l.oom_level.clone();
            p.cgroup = l.cgroup.clone();
            p.kernel_thread = l.kernel_thread;
            p.is_self = l.is_self;
        }
    }
    for l in local {
        if !elevated_pids.contains(&l.pid) {
            elevated.push(l.clone());
        }
    }
    elevated.sort_by_key(|p| p.pid);
    elevated
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_stat_basic() {
        // 真实 /proc/<pid>/stat 片段：pid (comm) state ppid pgrp session tty tpgid flags
        //   minflt cminflt majflt cmajflt utime stime cutime cstime priority nice threads itreal starttime
        let stat = "1234 (com.example.app) S 1 1234 1234 0 -1 4194304 \
                    100 0 0 0 15 7 0 0 20 0 12 0 987654 12345 6789";
        let p = ProcInfo::parse_stat(1234, stat).expect("应能解析");
        assert_eq!(p.pid, 1234);
        assert_eq!(p.name, "com.example.app");
        assert_eq!(p.state, "S");
        assert_eq!(p.ppid, 1);
        assert_eq!(p.utime, 15);
        assert_eq!(p.stime, 7);
        assert_eq!(p.cpu_total, 22);
        assert_eq!(p.nice, 0);
        assert_eq!(p.threads, 12);
        assert_eq!(p.starttime, 987654);
        assert!(!p.running);
    }

    #[test]
    fn parse_stat_with_spaces_in_name() {
        let stat = "42 (my proc) R 0 42 42 0 -1 0 0 0 0 0 5 0 0 0 20 0 1 0 100 0 0";
        let p = ProcInfo::parse_stat(42, stat).unwrap();
        assert_eq!(p.name, "my proc");
        assert!(p.running);
        assert_eq!(p.utime, 5);
    }

    #[test]
    fn oom_buckets() {
        assert_eq!(oom_bucket(-1000), "persistent");
        assert_eq!(oom_bucket(-800), "foreground");
        assert_eq!(oom_bucket(0), "background");
        assert_eq!(oom_bucket(500), "unknown");
    }

    #[test]
    fn size_parsing() {
        assert_eq!(parse_size_kb("1024"), Some(1024));
        assert_eq!(parse_size_kb("2M"), Some(2048));
        assert_eq!(parse_size_kb("1G"), Some(1024 * 1024));
        assert_eq!(parse_size_kb("512K"), Some(512));
        assert_eq!(parse_size_kb("0"), Some(0));
    }

    #[test]
    fn parse_toybox_ps() {
        let text = "USER       PID  PPID     VSZ    RSS  NI STAT NAME                  ARGS\n\
                    root         1     0 12345678  12345   0 S    init                  /init second_stage\n\
                    u0_a123   5678     1 22334455  67890  10 S com.example.app      com.example.app\n";
        let list = parse_process_table(text);
        assert_eq!(list.len(), 2);
        assert_eq!(list[0].pid, 1);
        assert_eq!(list[0].name, "init");
        assert_eq!(list[0].uid, 0);
        assert_eq!(list[0].nice, 0);
        assert_eq!(list[1].pid, 5678);
        assert_eq!(list[1].uid, 10123); // u0_a123 -> 0*100000 + 10000 + 123
        assert_eq!(list[1].nice, 10);
        assert!(list[1].cmdline.contains("com.example.app"));
    }

    #[test]
    fn parse_aosp_user_column() {
        assert_eq!(parse_user("u0_a123"), 10123);
        assert_eq!(parse_user("u10_a45"), 1010045);
        assert_eq!(parse_user("u0_a500"), 10500);
        assert_eq!(parse_user("1000"), 1000);
        assert_eq!(parse_user("root"), 0);
        assert_eq!(parse_user("system"), 1000);
        assert_eq!(parse_user("shell"), 2000);
        assert_eq!(parse_user("unknown"), -1);
    }

    #[test]
    fn merge_is_a_union() {
        // elevated 里没有的本地进程应被并入，避免列表为空
        let local = vec![
            ProcInfo { pid: 1, uid: 0, name: "init".into(), ..Default::default() },
            ProcInfo { pid: 2, uid: 0, name: "kthreadd".into(), ..Default::default() },
        ];
        let elevated = vec![ProcInfo { pid: 1, name: "init".into(), ..Default::default() }];
        let merged = merge_processes(elevated, &local);
        assert_eq!(merged.len(), 2);
        assert_eq!(merged[0].pid, 1);
        assert_eq!(merged[1].pid, 2);
    }

    #[test]
    fn parse_toybox_real_columns() {
        // 与 PrivilegeManager 实际下发的列集合一致：
        // PID,USER,UID,PPID,STAT,VSZ,RSS,NI,TCNT,NAME,ARGS
        let text = "PID   USER      UID   PPID STAT     VSZ    RSS NI TCNT NAME                  ARGS\n\
                    1     root        0      0 S    1074584  12345  0    1 init                  init second_stage\n\
                    14258 u0_a1499 11499   1024 S    6666666 245400  0   52 com.whynbnb.monitory  com.whynbnb.monitory\n";
        let list = parse_process_table(text);
        assert_eq!(list.len(), 2);
        let app = list.iter().find(|p| p.pid == 14258).expect("应用进程");
        assert_eq!(app.uid, 11499);
        assert_eq!(app.ppid, 1024);
        assert_eq!(app.threads, 52); // TCNT
        assert_eq!(app.rss_kb, 245400); // KB，无需换算
        assert_eq!(app.vsize_kb, 6666666);
        assert_eq!(app.nice, 0);
        assert!(app.running == false);
        assert_eq!(app.name, "com.whynbnb.monitory");
    }

    #[test]
    fn parse_toybox_default_ps_a() {
        // Android 默认 `ps -A` 的列：PID USER PPID VSIZE RSS WCHAN ADDR S NAME
        let text = "PID   USER      PPID  VSIZE  RSS   WCHAN   ADDR  S NAME\n\
                    1     root         0   25544  2772  SyS_epoll_init 0     S init\n\
                    14258 u0_a1499     1024 6666666 245400 do_epoll_wait  0 S com.whynbnb.monitory\n";
        let list = parse_process_table(text);
        assert_eq!(list.len(), 2);
        let app = list.iter().find(|p| p.pid == 14258).unwrap();
        assert_eq!(app.uid, 11499);
        assert_eq!(app.vsize_kb, 6666666); // VSIZE 别名
        assert_eq!(app.rss_kb, 245400);
        assert_eq!(app.name, "com.whynbnb.monitory");
    }

    #[test]
    fn dedup_thread_rows() {
        // 请求 TCNT 时 toybox 每个线程输出一行，PID/NAME 复用进程值。
        // 这里 3 行同属 PID 100，应合并为一条。
        let text = "PID   USER   UID   PPID STAT   VSZ    RSS NI TCNT %CPU NAME        ARGS\n\
                    100   u0_a1  10001 1    S    1000   500  0  3    1.5  com.app     com.app\n\
                    100   u0_a1  10001 1    S    1000   500  0  3    1.5  com.app     com.app\n\
                    100   u0_a1  10001 1    S    1000   500  0  3    1.5  com.app     com.app\n\
                    200   u0_a2  10002 1    S    2000   800  0  1    0.0  other       other\n";
        let list = parse_process_table(text);
        assert_eq!(list.len(), 2);
        let app = list.iter().find(|p| p.pid == 100).unwrap();
        assert_eq!(app.threads, 3);
        assert!((app.cpu_percent - 1.5).abs() < 0.001);
        assert_eq!(app.uid, 10001);
    }

    #[test]
    fn merge_fills_missing_fields() {
        let local = vec![ProcInfo {
            pid: 100,
            uid: 10123,
            rss_kb: 4096,
            vsize_kb: 8192,
            cmdline: "/system/bin/foo --bar".into(),
            threads: 4,
            oom_score_adj: -700,
            oom_level: "foreground".into(),
            ..Default::default()
        }];
        let elevated = vec![ProcInfo {
            pid: 100,
            uid: -1,
            rss_kb: 0,
            name: "foo".into(),
            ..Default::default()
        }];
        let merged = merge_processes(elevated, &local);
        assert_eq!(merged.len(), 1);
        assert_eq!(merged[0].uid, 10123);
        assert_eq!(merged[0].rss_kb, 4096);
        assert_eq!(merged[0].threads, 4);
        assert_eq!(merged[0].oom_level, "foreground");
        assert_eq!(merged[0].cmdline, "/system/bin/foo --bar");
    }
}
