import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/native_bridge.dart';
import '../rust/api.dart';
import '../rust/proc.dart';
import '../state/app_state.dart';
import '../state/icon_state.dart';
import '../util/format.dart';
import 'theme.dart';
import 'widgets.dart';

enum ProcSort { cpu, mem, name, pid, threads }

extension on ProcSort {
  String get label => switch (this) {
        ProcSort.cpu => 'CPU',
        ProcSort.mem => '内存',
        ProcSort.name => '名称',
        ProcSort.pid => 'PID',
        ProcSort.threads => '线程',
      };
}

/// 进程范围筛选。
enum ProcScope { all, apps, system }

extension on ProcScope {
  String get label => switch (this) {
        ProcScope.all => '全部',
        ProcScope.apps => '应用',
        ProcScope.system => '系统',
      };
}

/// 双窗格模式下当前选中的进程及其归属应用信息。
class _ProcSelection {
  final ProcInfo proc;
  final AppInfo? app;
  final String? packageName;

  const _ProcSelection({required this.proc, this.app, this.packageName});
}

class ProcessPage extends ConsumerStatefulWidget {
  const ProcessPage({super.key});

  @override
  ConsumerState<ProcessPage> createState() => _ProcessPageState();
}

class _ProcessPageState extends ConsumerState<ProcessPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();

  ProcSort _sort = ProcSort.cpu;
  ProcScope _scope = ProcScope.apps;
  bool _descending = true;
  bool _showKernel = false;

  /// 顶部统计/搜索/筛选是否展开。仅当列表位于最顶部时展开。
  bool _headerExpanded = true;

  /// 横屏平板双窗格模式下右侧详情所对应的进程。
  _ProcSelection? _selected;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onScroll() {
    // 只在贴近顶部时展开；一旦开始下滑就折叠，滚回顶部再展开。
    final atTop = _scroll.offset <= 2.0;
    if (atTop != _headerExpanded) {
      setState(() => _headerExpanded = atTop);
    }
  }

  List<ProcInfo> _filtered(ProcessSnapshot snap, AppCatalog catalog) {
    final q = _search.text.trim().toLowerCase();
    var list = snap.processes.where((p) {
      // 内核线程单独开关控制
      if (p.kernelThread) {
        if (!_showKernel) return false;
      } else {
        final isApp = p.uid >= 10000;
        switch (_scope) {
          case ProcScope.apps:
            if (!isApp) return false;
          case ProcScope.system:
            if (isApp) return false;
          case ProcScope.all:
            break;
        }
      }
      if (q.isEmpty) return true;
      final app = catalog.byUidOrNull(p.uid);
      return p.name.toLowerCase().contains(q) ||
          p.pid.toString().contains(q) ||
          p.uid.toString().contains(q) ||
          (app?.label.toLowerCase().contains(q) ?? false) ||
          (app?.packageName.toLowerCase().contains(q) ?? false) ||
          p.cmdline.toLowerCase().contains(q);
    }).toList();

    int cmp(ProcInfo a, ProcInfo b) {
      final r = switch (_sort) {
        ProcSort.cpu => a.cpuPercent.compareTo(b.cpuPercent),
        ProcSort.mem => a.rssKb.compareTo(b.rssKb),
        ProcSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        ProcSort.pid => a.pid.compareTo(b.pid),
        ProcSort.threads => a.threads.compareTo(b.threads),
      };
      return _descending ? -r : r;
    }

    list.sort(cmp);
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final procState = ref.watch(processProvider);
    final catalog = ref.watch(appCatalogProvider).value ?? AppCatalog.empty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('进程'),
        actions: [
          IconButton(
            tooltip: '诊断',
            onPressed: _showDiagnostics,
            icon: const Icon(Icons.bug_report_outlined),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.read(processProvider.notifier).tick(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: procState.snapshot == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final snap = procState.snapshot!;
                // 横屏平板：列表 + 详情双窗格；手机竖屏：单列表 + 底部弹层。
                if (constraints.maxWidth >= Breakpoints.expanded) {
                  return _wideBody(snap, catalog);
                }
                return _body(snap, catalog);
              },
            ),
    );
  }

  /// 可折叠头部：展开时按自然高度显示，折叠时收为 0，用 AnimatedSize 平滑过渡。
  Widget _header(ProcessSnapshot snap) {
    return ClipRect(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _headerExpanded
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _summary(snap),
                  _toolbar(),
                  const Divider(height: 1),
                ],
              )
            : const SizedBox(width: double.infinity),
      ),
    );
  }

  Widget _body(ProcessSnapshot snap, AppCatalog catalog) {
    // 折叠后仅列表可见，且列表始终贴顶（不会在下方留白）。
    return Column(
      children: [
        _header(snap),
        Expanded(child: _list(snap, catalog)),
      ],
    );
  }

  Widget _wideBody(ProcessSnapshot snap, AppCatalog catalog) {
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Column(
            children: [
              _header(snap),
              Expanded(child: _list(snap, catalog, twoPane: true)),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(flex: 4, child: _detailPane(snap)),
      ],
    );
  }

  Widget _detailPane(ProcessSnapshot snap) {
    final sel = _selected;
    if (sel == null) {
      return const EmptyHint(
        icon: Icons.ads_click,
        title: '选择进程查看详情',
        message: '点击左侧列表中的进程，在此查看详情并执行操作',
      );
    }
    // 尽量使用最新一次采样的进程信息（CPU、内存等随刷新更新）。
    var proc = sel.proc;
    for (final p in snap.processes) {
      if (p.pid == proc.pid) {
        proc = p;
        break;
      }
    }
    return _ProcessDetailView(
      key: ValueKey(proc.pid),
      proc: proc,
      app: sel.app,
      packageName: sel.packageName,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
    );
  }

  void _select(ProcInfo p, AppInfo? app, AppCatalog catalog) {
    setState(() {
      _selected = _ProcSelection(
        proc: p,
        app: app,
        packageName: app?.packageName ?? catalog.packageFor(p.name, p.cmdline),
      );
    });
  }

  Widget _summary(ProcessSnapshot snap) {
    final cpu = snap.overallCpuPercent;
    final mem = snap.mem;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          _metric('CPU', '${Fmt.num2(cpu)}%', cpu / 100, '${snap.ncpu} 核'),
          const SizedBox(width: Dim.gap),
          _metric('内存', Fmt.percent(mem.usedPercent), mem.usedPercent / 100,
              Fmt.kb(mem.usedKb)),
          const SizedBox(width: Dim.gap),
          _metric('进程', '${snap.totalCount}', 0, '运行 ${snap.runningCount}'),
        ],
      ),
    );
  }

  Widget _metric(String title, String value, double ratio, String sub) {
    return Expanded(
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(value,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            MetricBar(value: ratio * 100, height: 5),
            const SizedBox(height: 3),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _toolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: '搜索名称 / PID / UID / 应用',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _sortButton(),
              const SizedBox(width: 8),
              Expanded(child: _scopeSelector()),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _showKernel ? '隐藏内核线程' : '显示内核线程',
                onPressed: () => setState(() => _showKernel = !_showKernel),
                icon: Icon(_showKernel
                    ? Icons.memory
                    : Icons.memory_outlined),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _descending ? '降序' : '升序',
                onPressed: () => setState(() => _descending = !_descending),
                icon: Icon(_descending
                    ? Icons.arrow_downward
                    : Icons.arrow_upward),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _scopeSelector() {
    return SegmentedButton<ProcScope>(
      segments: ProcScope.values
          .map((s) => ButtonSegment(value: s, label: Text(s.label)))
          .toList(),
      selected: {_scope},
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        padding: WidgetStatePropertyAll(
          const EdgeInsets.symmetric(horizontal: 6),
        ),
      ),
      onSelectionChanged: (set) => setState(() => _scope = set.first),
    );
  }

  Widget _sortButton() {
    return MenuAnchor(
      builder: (context, controller, child) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.sort, size: 16),
        label: Text('按${_sort.label}'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
      menuChildren: ProcSort.values
          .map((s) => MenuItemButton(
                onPressed: () => setState(() {
                  _sort = s;
                  _descending = s != ProcSort.name && s != ProcSort.pid;
                }),
                child: Text(s.label),
              ))
          .toList(),
    );
  }

  Widget _list(ProcessSnapshot snap, AppCatalog catalog, {bool twoPane = false}) {
    final list = _filtered(snap, catalog);
    if (list.isEmpty) {
      final hiddenByFilter = snap.processes.isNotEmpty;
      return EmptyHint(
        icon: hiddenByFilter ? Icons.filter_alt_off : Icons.search_off,
        title: hiddenByFilter ? '没有匹配的进程' : '未获取到进程',
        message: hiddenByFilter
            ? '试试调整范围、筛选或搜索条件'
            : '请检查权限通道是否可用，或点击右上角“诊断”查看原始 ps 输出',
      );
    }
    // 滚动折叠：始终贴回顶部（负 offset 在滚动视图中按 0 处理）。
    return NotificationListener<ScrollNotification>(
      onNotification: (_) => false,
      child: ListView.separated(
        controller: _scroll,
        itemCount: list.length,
        padding: EdgeInsets.zero,
        separatorBuilder: (_, _) => const Divider(indent: 76, height: 1),
        itemBuilder: (context, i) => _row(list[i], catalog, twoPane: twoPane),
      ),
    );
  }

  Widget _row(ProcInfo p, AppCatalog catalog, {bool twoPane = false}) {
    final scheme = Theme.of(context).colorScheme;
    final app = catalog.byUidOrNull(p.uid);
    final label = app?.label.isNotEmpty == true ? app!.label : shortName(p.name);
    final sub = StringBuffer('PID ${p.pid}');
    if (p.uid >= 0) sub.write('  ·  UID ${p.uid}');
    if (p.threads > 0) sub.write('  ·  ${p.threads} 线程');
    final selected = twoPane && _selected?.proc.pid == p.pid;

    return ListTile(
      selected: selected,
      selectedTileColor: scheme.primary.withValues(alpha: 0.10),
      selectedColor: scheme.primary,
      onTap: twoPane
          ? () => _select(p, app, catalog)
          : () => _showDetail(p, app, catalog),
      leading: _AppAvatar(
        kernel: p.kernelThread,
        label: label,
        packageName: app?.packageName ??
            catalog.packageFor(p.name, p.cmdline),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (p.isSelf)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Pill('本机', icon: Icons.smartphone),
            ),
        ],
      ),
      subtitle: Text(sub.toString(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${Fmt.num2(p.cpuPercent)}%',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: p.cpuPercent > 0.05
                  ? loadColor(context, p.cpuPercent)
                  : scheme.onSurfaceVariant,
            ),
          ),
          Text(
            Fmt.kb(p.rssKb),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  void _showDetail(ProcInfo p, AppInfo? app, AppCatalog catalog) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      // 平板上限制弹层宽度并水平居中，避免横跨整块屏幕。
      constraints: _sheetConstraints(context),
      builder: (ctx) => _ProcessDetailSheet(
        proc: p,
        app: app,
        packageName: app?.packageName ?? catalog.packageFor(p.name, p.cmdline),
      ),
    );
  }

  void _showDiagnostics() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: _sheetConstraints(context),
      builder: (ctx) => const _DiagnosticsSheet(),
    );
  }

  BoxConstraints _sheetConstraints(BuildContext context) => BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.sizeOf(context).height,
      );
}

/// 进程头像：优先应用图标，其次首字母，内核线程用内存图标。
class _AppAvatar extends ConsumerWidget {
  final bool kernel;
  final String label;
  final String? packageName;

  const _AppAvatar({
    required this.kernel,
    required this.label,
    this.packageName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    Widget fallback;
    if (kernel) {
      fallback = Icon(Icons.memory, size: 22, color: scheme.onSurfaceVariant);
    } else if (label.isEmpty) {
      fallback = Icon(Icons.android, size: 22, color: scheme.onSurfaceVariant);
    } else {
      fallback = Text(
        label.characters.first.toUpperCase(),
        style: TextStyle(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          fontSize: 17,
        ),
      );
    }

    Widget content = fallback;
    final pkg = packageName;
    if (pkg != null && !kernel) {
      final cached = IconRepository.instance.imageFor(pkg);
      if (cached != null) {
        content = _iconImage(cached);
      } else {
        content = FutureBuilder<ui.Image?>(
          future: IconRepository.instance.load(pkg),
          builder: (ctx, snap) {
            final img = snap.data;
            return img == null ? fallback : _iconImage(img);
          },
        );
      }
    }

    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: content,
      ),
    );
  }

  Widget _iconImage(ui.Image image) => RawImage(
        image: image,
        width: 34,
        height: 34,
        fit: BoxFit.contain,
      );
}

/// 诊断面板：展示当前权限状态、生效通道与原始 `ps` 输出，便于排查提权通道问题。
class _DiagnosticsSheet extends ConsumerStatefulWidget {
  const _DiagnosticsSheet();

  @override
  ConsumerState<_DiagnosticsSheet> createState() => _DiagnosticsSheetState();
}

class _DiagnosticsSheetState extends ConsumerState<_DiagnosticsSheet> {
  String? _id;
  String? _ps;
  String? _err;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bridge = NativeBridge.instance;
    final id = await bridge.exec('id');
    final text = await bridge.processTable();
    final parsed = (text != null && text.trim().isNotEmpty)
        ? await parseProcessTable(text: text)
        : const <ProcInfo>[];
    if (!mounted) return;
    setState(() {
      _id = 'ok=${id.ok} code=${id.code}\n'
          'stdout: ${id.stdout.trim()}\n'
          'stderr: ${id.stderr.trim()}';
      _ps = text == null
          ? '（未返回进程表，可能未提权或命令失败）'
          : '解析到 ${parsed.length} 个进程\n\n'
              '${text.length > 4000 ? '${text.substring(0, 4000)}\n…（已截断）' : text}';
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(privilegeProvider);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text('诊断', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoRow('生效通道', st.activeName, dense: true),
                for (final p in st.providers)
                  InfoRow(p.displayName,
                      '${p.available ? "可用" : "不可用"} · ${p.detail}',
                      dense: true),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader('提权执行身份 (id)', icon: Icons.badge_outlined),
          Panel(
            child: SelectableText(
              _id ?? '加载中…',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader('原始进程表 (ps)', icon: Icons.list_alt),
          Panel(
            child: _loading
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : SelectableText(
                    _ps ?? _err ?? '—',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.35,
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _loading = true;
                _id = null;
                _ps = null;
              });
              _load();
            },
            icon: const Icon(Icons.refresh),
            label: const Text('重新检测'),
          ),
        ],
      ),
    );
  }
}

/// 手机端的进程详情底部弹层。
class _ProcessDetailSheet extends StatelessWidget {
  final ProcInfo proc;
  final AppInfo? app;
  final String? packageName;

  const _ProcessDetailSheet({
    required this.proc,
    this.app,
    this.packageName,
  });

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (ctx, scroll) => _ProcessDetailView(
        proc: proc,
        app: app,
        packageName: packageName,
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      ),
    );
  }
}

/// 进程详情内容：手机端嵌入底部弹层，横屏平板嵌入右侧详情窗格。
class _ProcessDetailView extends ConsumerStatefulWidget {
  final ProcInfo proc;
  final AppInfo? app;
  final String? packageName;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;

  const _ProcessDetailView({
    super.key,
    required this.proc,
    this.app,
    this.packageName,
    this.controller,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 32),
  });

  @override
  ConsumerState<_ProcessDetailView> createState() => _ProcessDetailViewState();
}

class _ProcessDetailViewState extends ConsumerState<_ProcessDetailView> {
  String? _detail;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    try {
      final txt = await processDetail(pid: widget.proc.pid);
      if (mounted) setState(() => _detail = txt);
    } catch (e) {
      if (mounted) setState(() => _detail = '读取失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.proc;
    final app = widget.app;
    final elevated = ref.watch(privilegeProvider).elevated;
    return ListView(
        controller: widget.controller,
        padding: widget.padding,
        children: [
          Row(
            children: [
              _AppAvatar(
                kernel: p.kernelThread,
                label: app?.label.isNotEmpty == true
                    ? app!.label
                    : shortName(p.name),
                packageName: widget.packageName,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  app?.label.isNotEmpty == true
                      ? app!.label
                      : shortName(p.name),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Pill(p.state.isEmpty ? '?' : p.state,
                  color: Theme.of(context).colorScheme.primary,
                  icon: Icons.circle),
            ],
          ),
          if (app != null)
            Text(app.packageName,
                style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          Panel(
            child: Column(
              children: [
                InfoRow('PID', '${p.pid}'),
                InfoRow('父进程', '${p.ppid}'),
                InfoRow('UID', p.uid >= 0 ? '${p.uid}' : '—'),
                InfoRow('状态', '${stateLabel(p.state)} (${p.state})'),
                InfoRow('调度级别', oomLabel(p.oomLevel)),
                InfoRow('CPU', '${Fmt.num2(p.cpuPercent)}%'),
                InfoRow('常驻内存', Fmt.kb(p.rssKb)),
                InfoRow('虚拟内存', Fmt.kb(p.vsizeKb)),
                InfoRow('线程数', '${p.threads}'),
                InfoRow('Nice', '${p.nice}'),
                InfoRow('优先级', '${p.priority}'),
                InfoRow('命令行', p.cmdline.isEmpty ? p.name : p.cmdline),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed:
                      _busy ? null : () => _kill(signal: 15, forceStop: false),
                  icon: const Icon(Icons.bolt, size: 18),
                  label: const Text('终止 (SIGTERM)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      _busy ? null : () => _kill(signal: 9, forceStop: false),
                  icon: const Icon(Icons.power_settings_new, size: 18),
                  label: const Text('强杀'),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        Theme.of(context).colorScheme.errorContainer,
                    foregroundColor:
                        Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          if (app != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _kill(signal: 9, forceStop: true),
              icon: const Icon(Icons.app_blocking, size: 18),
              label: Text('强制停止 ${app.label}'),
            ),
          ],
          if (!elevated)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '提示：普通权限只能操作本应用自身的进程，其它进程需 Shizuku / Dhizuku / adb。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          const SizedBox(height: 20),
          const SectionHeader('原生详情', icon: Icons.memory),
          Panel(
            child: _detail == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : SelectableText(
                    _detail!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
          ),
        ],
    );
  }

  Future<void> _kill({required int signal, required bool forceStop}) async {
    setState(() => _busy = true);
    final res = await NativeBridge.instance.kill(
      pid: widget.proc.pid,
      signal: signal,
      packageName: forceStop ? widget.app?.packageName : null,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.ok ? '操作已执行' : (res.stderr.isEmpty ? '操作失败' : res.stderr))),
    );
    ref.read(processProvider.notifier).tick();
  }
}
