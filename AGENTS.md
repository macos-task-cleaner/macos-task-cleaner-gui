# macOS Task Cleaner GUI - Agent Guidelines & Engineering Constraints

This document defines the architectural conventions, engineering rules, and hard constraints for AI coding agents operating on the `macos-task-cleaner-gui` codebase.

---

## 1. Global Operating Policies

1. **Strict No-Emoji Policy**:
   * Never output Unicode emojis in code, comments, Git commit messages, logs, UI strings, documentation, or responses.
   * Use plain text prefixes for emphasis or status (e.g., `[INFO]`, `[WARN]`, `[SUCCESS]`, `*`, `-`).

2. **Workspace Delivery Principle**:
   * All deliverables, source code modifications, scripts, and documentation must physically persist within the local workspace directory.
   * Never leave deliverables exclusively in hidden cache directories.

3. **Clickable File Links**:
   * All file paths and symbol references in explanations must use the `file://` scheme (e.g. `file:///Users/don/work/git/macos-task-cleaner-gui/Sources/TaskCleanerMenuView.swift`).

---

## 2. Architecture Overview (v2 Acyclic Layered Architecture)

`TaskCleaner.app` is a lightweight macOS menu bar utility built using Swift 5.9+ and SwiftUI, integrated with AppKit, organized into a strictly acyclic 3-target SwiftPM package (`Package.swift`):

### Layer 0-2: Pure Domain, Telemetry & Infrastructure (`Modules/TaskCleanerCore` -> `TaskCleanerCore` library)
* `Modules/TaskCleanerCore/Domain/`: Pure `Sendable` models (`ProcessModels.swift`), deterministic tie-breaking `ProcessSorter.swift`, and platform-independent `ShortcutModels.swift` (`ShortcutBinding`, `ShortcutModifierMask`, `KeyCodeCatalog`).
* `Modules/TaskCleanerCore/Telemetry/`: `AppTelemetry.swift` (`TelemetryCalculator`) and `ProcessTreeAggregator.swift` (locale-resilient `/bin/ps` parser, longest-prefix `.app` bundle attribution, memoized $O(N)$ PPID lineage resolution).
* `Modules/TaskCleanerCore/Infrastructure/`: Deadlock-free `SubprocessRunner.swift` (concurrent pipe draining + timeout), unified `ConfigPathResolver.swift`, `ShellAndScriptEscaping.swift` (AppleScript/POSIX escaping + exact shell RC PATH inspector), and protocol-backed `PreferencesStore.swift`.
* `Modules/TaskCleanerCore/Ports/`: Acyclic service protocols (`ServicePorts.swift`) decoupling ViewModels from macOS concrete services.

### Layer 3-4: macOS AppKit / SwiftUI Application (`Sources/` -> `TaskCleanerGUI` executable)
* `Sources/TaskCleanerApp.swift`: Composition root (`AppContainer`), `TrayIconHelper`, and `MenuBarExtra` declaration with `.menuBarExtraStyle(.window)`.
* `Sources/Models.swift`: `@_exported import TaskCleanerCore` plus AppKit/I18n view helper extensions.
* `Sources/Services/`: Platform adapters (`MTCBridge.swift`, `ProcessTelemetrySampler.swift`, `CliIntegrationManager.swift`, `AccessibilityManager.swift`, `GlobalShortcutManager.swift`, `LaunchAtLoginManager.swift`, `AppDisplayNameResolver.swift`, `AppIconCache.swift`).
* `Sources/ViewModels/`: State coordinators (`TaskCleanerViewModel.swift` with single-flight generation-gated refresh & cached sorted projections; `ShortcutRecorderViewModel.swift`).
* `Sources/Views/`: Modular SwiftUI popover (`TaskCleanerMenuView.swift`), `ShortcutRecorderView.swift` (`NSWindowDelegate` leak-free panel), and `Components/` (`LiquidGlassComponents.swift`, `HeaderBarView.swift`, `PromptBannersView.swift`, `ActionSummaryCardView.swift`, `SegmentedTabBarView.swift`, `ProcessListView.swift`, `ProcessRowView.swift`, `FooterSettingsBarView.swift`).
* `Sources/I18n.swift`: 24-language internationalization dictionary and runtime locale resolution (kept at root path for script compatibility).

### Verification & Packaging
* `Tests/TaskCleanerCoreTests/`: XCTest unit and pipe-deadlock integration test suite executed automatically in CI (`swift test --parallel`).
* `scripts/build_app.sh`: Automated compilation, incremental Rust engine rebuild detection, App Bundle assembly, and DMG/ZIP disk image packaging.

---

## 3. SwiftUI & AppKit Hard Constraints (Lessons Learned)

### A. Window Auto-Resizing & Anchoring (`MenuBarExtraWindow`)
* **Problem**: macOS `MenuBarExtraWindow` does not automatically reduce its frame height when child SwiftUI views disappear or collapse. Left unhandled, content shrinks while the window remains tall, creating empty space or causing views to shift.
* **Rule**:
  * The top-level container in `TaskCleanerMenuView` must be `ZStack(alignment: .top)` to ensure views are anchored to the top under the status item, never centered vertically.
  * Always attach `WindowAutoResizer(targetWidth: 310)` to the root view.
  * When content `fittingSize.height` changes, `WindowAutoResizer` must calculate `heightDiff = currentFrame.height - fitting.height` and update `window.setFrame(...)` by shifting `origin.y += heightDiff` so that the window's `maxY` (anchored to the menu bar) remains constant.

### B. Material Transitions & CABackdropLayer Ghosting
* **Problem**: Components wrapped in `SystemCard` use `.background(RoundedRectangle(...).fill(.thinMaterial))` and `.overlay(RoundedRectangle(...).strokeBorder(...))`. In macOS AppKit, `Material` is backed by `NSVisualEffectView` and CoreAnimation `CABackdropLayer`, which **does not support opacity animation**.
* **Rule**:
  * Never apply `.transition(.opacity)` or `.transition(.move(edge: .top))` to views containing `.thinMaterial` or `SystemCard`.
  * If animated dismissal is needed, either dismiss views atomically (`shouldShow = false`) or animate inner content opacity while keeping background removal clean.
  * Dismissals must not trigger transitions that translate views into the header or outer frame bounds.

### C. State Mutation Decoupling in UI Actions
* **Problem**: Concurrently modifying an observed state (e.g. `shouldShowPrompt = false`) and an un-animated property on another `@ObservedObject` (e.g. `viewModel.statusMessage = ...`) within the same runloop turn can abort in-flight transitions, freezing temporary view states.
* **Rule**:
  * Decouple secondary UI messages or async status updates using `DispatchQueue.main.asyncAfter` or task scheduling.

### D. AppKit PopUpButton & Menu Sizing
* **Problem**: SwiftUI `Menu` with `.menuStyle(.borderlessButton)` creates an AppKit `NSPopUpButton`. By default, AppKit calculates the button's intrinsic width to fit the longest menu item title (e.g., 107pt for language names). An icon-only label will be padded out to 107pt, pushing adjacent buttons far away.
* **Rule**:
  * When defining an icon-only `Menu` (such as the globe language switcher), always specify `.frame(width: 16, height: 16)` directly on the `Menu` itself, not just on the label's inner `Image`.
  * Keep the globe icon immediately adjacent to the "Quit" button with tight spacing (`HStack(spacing: 6)`).

### E. Right-to-Left (RTL) Layout Adaptations
* **Problem**: In-app language switching to RTL locales (such as Arabic `.ar`) does not automatically alter SwiftUI or AppKit layout direction if left unhandled.
* **Rule**:
  * Inject `.environment(\.layoutDirection, i18n.layoutDirection)` at the root view in `TaskCleanerMenuView`.
  * Pass `isRTL` to `WindowAutoResizer` to synchronize `contentView.userInterfaceLayoutDirection = isRTL ? .rightToLeft : .leftToRight` on the AppKit `NSWindow`.
  * Avoid hardcoded absolute horizontal offsets; use directional logic (e.g. `offset(x: i18n.isRTL ? -3 : 3)`) and directional alignments (`.leading` / `.trailing`).

### F. AppKit Termination & Protected App Management
* **Problem**: macOS `launchd` monitors `Finder`. If killed via raw POSIX signals, `launchd` treats it as a crash and immediately respawns it.
* **Rule**:
  * All foreground applications displayed in `NativeProtectedRow` (including Finder) can be removed from protection by the user via the "Remove" button, moving them to the targets list.
  * When Finder is terminated (either via individual trash icon or batch clean), the underlying `mtc` engine utilizes native AppKit `NSRunningApplication.terminate()` so that Finder exits cleanly without `launchd` respawning it.

### G. Native macOS Context Menus & Action Symmetry
* **Rule**:
  * All application rows (both `NativeTargetRow` and `NativeProtectedRow`) must maintain identical 44pt trailing control footprints (primary action icon + three-dot `Menu`).
  * Both row types must attach full native `.contextMenu` containing `Reveal in Finder` (`folder`), clipboard tools (`doc.on.doc`, `number`), and tier/lifecycle actions.
  * Secondary menus (such as the action section split chevron and footer gear menu) must use SF Symbols with `Label(...)` for authentic macOS vibrancy aesthetics.

### H. Accessibility Permission & TCC Synchronization
* **Problem**:
  1. Polling via default RunLoop mode (`Timer.scheduledTimer`) gets frozen during AppKit menu tracking (`NSEventTrackingRunLoopMode`), preventing live UI updates while the menu is open.
  2. Ad-hoc signed binaries (`codesign -s -`) bind permissions strictly to their ephemeral CDHash. Recompiling invalidates prior TCC grants in System Settings.
  3. Menus with warning symbols (`exclamationmark.triangle`) look like errors; they must use the standard system accessibility symbol (`accessibility`) and display `✓` upon authorization.
  4. Top prompt banners can disrupt window geometry if `appListView` does not dynamically subtract banner height from its 230pt baseline.
* **Rule**:
  * Always register `DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.accessibility.api"))` to receive instant system-wide authorization broadcasts.
  * Always schedule monitoring timers on `RunLoop.main` in `.common` mode so tracking menus never starve detection.
  * Use the standard system `accessibility` symbol for accessibility settings items and inline banners.
  * `appListView` must dynamically calculate `listHeight = 230.0 - (launchPrompt ? 65 : 0) - (accessibilityPrompt ? 34 : 0)` to guarantee the 460pt total window height remains rigid and bottom toolbars are never pushed out.
  * `scripts/build_app.sh install` must always execute `swift build -c release` to ensure new code changes are physically compiled into the app bundle.

### I. Deep Multi-Process & Virtual Machine Memory Aggregation
* **Problem**:
  1. Naive single-PID measurement via `proc_pidinfo(pid, PROC_PIDTASKINFO)` only queries the main frontmost GUI process (e.g. Parallels `prl_client_app` at ~200MB, Chrome browser process at ~280MB).
  2. Complex applications distribute heavy workloads into helper daemons, renderers, and hypervisor VMs (e.g. Parallels `prl_vm_app` taking 4GB-6GB).
  3. Hypervisor/virtualization processes often run under UID 0 (`root`). Direct unprivileged calls to `proc_pidinfo` fail with `EPERM` (errno 1), causing VM memory to be completely missed.
* **Rule**:
  * Both Core (`macos-task-cleaner/src/app.rs`) and GUI (`ProcessTelemetrySampler.swift`) must perform deep multi-process aggregation.
  * Take a system process table snapshot via `/bin/ps -ax -o pid,ppid,rss,%cpu` (which executes in ~15ms and penetrates UID 0 / EPERM barriers thanks to macOS `/bin/ps` setuid root privileges).
  * Associate all system processes with their foreground application using two primary criteria:
    a) **Bundle Directory Ownership**: Binary path (`proc_pidpath`) starts with `<App.bundleURL.path>/` (e.g. `/Applications/Parallels Desktop.app/...`).
    b) **Process Hierarchy Lineage**: Ancestor chain in PPID tree resolves to the application's root PID.
  * Always sum aggregated memory (RSS) and CPU across all associated sub-processes.
  * `scripts/build_app.sh` must automatically check and compile the latest `mtc` Rust engine whenever core or CLI source files are newer than the target binary.

### J. Component Modularity, Icon Caching & Transient Status Debouncing
* **Problem**:
  1. Re-allocating `NSImage` icons (`NSWorkspace.shared.icon(forFile:)`) or vector `NSBezierPath` ellipsis images on every SwiftUI row render causes unnecessary CPU/disk overhead during 2-second live telemetry updates and scrolling.
  2. Launching uncancelled `Task { try? await Task.sleep(...); statusMessage = nil }` blocks across multiple user actions causes race conditions where an earlier task prematurely clears a newer status message.
  3. Running `AccessibilityManager` ambient 1-second timers indefinitely after TCC trust is already granted wastes background main-thread wakeups.
* **Rule**:
  * Conform all process entry models to `ProcessSortableEntry` and use `AppIconCache.shared` (`NSCache<NSString, NSImage>`) plus static template assets (`RowIconAssets.verticalEllipsis`).
  * Route all temporary status feedback through `TaskCleanerViewModel.showTransientStatus(_:duration:)`, which cancels any in-flight `statusDismissTask` before scheduling a new dismissal.
  * In `AccessibilityManager`, automatically stop ambient and burst polling tasks once `isTrusted == true`, relying on `com.apple.accessibility.api` notifications and window-key checks to re-verify trust.

### K. Subprocess Pipe Deadlock, Locale-Resilient Telemetry & Concurrency Hardening (v2 Audit)
* **Problems**:
  1. Calling `process.waitUntilExit()` before draining `Pipe.fileHandleForReading` in `MTCBridge` deadlocks whenever `mtc --json` exceeds the 16-64 KB macOS pipe buffer.
  2. Parsing `/bin/ps` `%cpu` without forcing `LC_ALL=C` / `LC_NUMERIC=C` silently drops every process row on European macOS locales that emit comma decimals (`14,5`).
  3. Calling `proc_pidpath` across all ~600 system processes on every 2s tick wastes syscalls and fails with `EPERM` on UID 0 VM helpers, whereas setuid `/bin/ps -ax -o pid=,ppid=,rss=,%cpu=,comm=` captures root executable paths directly.
  4. Untracked overlapping `refresh()` tasks and un-debounced `NSWorkspace` activation notifications can complete out of order and overwrite newer UI state; uncached `sortedTargets`/`sortedProtected` re-sort on every hover redraw.
  5. Closing `ShortcutRecorderWindowController` via the titlebar close button without `NSWindowDelegate.windowWillClose` leaves a leaked `NSEvent` local monitor active.
  6. Unescaped AppleScript string interpolation in `CliIntegrationManager` risks script injection, and checking `.local/bin` inside `~/.zshrc` for all `CliInstallLocation` values misreports `/usr/local/bin` PATH status.
* **Rules**:
  * Route all subprocess invocations through `TaskCleanerCore.SubprocessRunner` (concurrent stdout/stderr draining + bounded timeout + PID guard `pid > 1 && pid != getpid()`).
  * Always pass `SubprocessRunner.posixLocaleEnvironment()` to `/bin/ps` and route parsing/aggregation through `ProcessTreeAggregator` (which also accepts comma decimals, deduplicates foreground PIDs, requires `.app/` path boundaries, and memoizes PPID walks).
  * Pre-capture `NSRunningApplication.bundleURL?.path` on `@MainActor` before hopping to background tasks, prewarm `AppDisplayNameResolver` off-main, gate `TaskCleanerViewModel.refresh` with monotonic `refreshGeneration`, separate `isRefreshing` from `isMutating`, and cache sorted arrays.
  * Escape all AppleScript/shell inputs via `ShellAndScriptEscaping`, inspect shell profiles for the exact target directory (ignoring comments), and always invalidate `MTCBridge` binary cache after symlink install/uninstall.
  * Always conform `ShortcutRecorderWindowController` to `NSWindowDelegate` and stop local `NSEvent` monitors in `windowWillClose`.

### L. Native macOS Memory Pressure Bar & Frosted White Controls
* **Design**:
  * `ActionSummaryCardView` displays a compact macOS-native memory pressure bar (`kern.memorystatus_vm_pressure_level` + `100 - kern.memorystatus_level` + `host_statistics64` + `vm.swapusage`, zero subprocess overhead) alongside a unified `26pt` frosted-white split clean button (`xmark` + `0.5pt` divider + `20pt` mode chevron `Menu`).
  * Both the clean split button and `SegmentedTabBarView` selected pill share the same frosted-white glass palette (adapting to Dark and Light `colorScheme`) for visual cohesion inside the vibrancy popover.
  * Because the compact memory pressure card saves `36pt` vertically, `TaskCleanerMenuView.computeListHeight` uses a `266.0pt` baseline to maintain the rigid `460pt` popover height.
  * When `mach_host_self()` is called in `ProcessTelemetrySampler.sampleSystemMemory()`, always release the port send right with `defer { mach_port_deallocate(mach_task_self_, hostPort) }` to avoid Mach port leaks during 2-second polling.

---

## 4. Build & Verification Tiering (CRITICAL EFFICIENCY RULE)

1. **Daily Development & UI Micro-adjustments (Level 1 - STRICT)**:
   * For syntax check, type safety, and view logic verification, **ONLY execute `swift build`**.
   * On Apple Silicon, `swift build` compiles incrementally in 2-4 seconds.
   * **STRICTLY PROHIBITED**: Never run `./scripts/build_app.sh` during iterative UI styling, bug fixing, or feature development. `build_app.sh` invokes `create-dmg` which triggers macOS Finder AppleScript automation (`osascript`), causing 3-5 minute unhandled UI hangs in headless/background execution.

2. **Milestone / Release Packaging (Level 3 - EXPLICIT ONLY)**:
   * Only run `./scripts/build_app.sh arm64` when the user explicitly requests full DMG release packaging or a production distribution binary.
   * If running `build_app.sh` in the background, never poll `manage_task status`; wait for reactive completion notification.

3. **Post-Bugfix Build & Launch Protocol (MANDATORY)**:
   * After completing any bug fix or functional modification, the agent **MUST** automatically execute the following commands to install and launch the updated application for user testing:
     ```bash
     # 1. 编译并安装到 /Applications (耗时约 5-8 秒，仅组装应用 Bundle 与本地签名，自动跳过 DMG 打包)
     ./scripts/build_app.sh install

     # 2. 重新启动已安装的应用供用户测试
     open /Applications/TaskCleaner.app
     ```
   * Never run full DMG packaging (`./scripts/build_app.sh arm64` / `all`) for bug testing; strictly use `./scripts/build_app.sh install`.

---

## 5. Internationalization (I18n) Manual Trigger Policy (STRICT IRONCLAD RULE)

* **User Manual Trigger Only (绝对禁止自动翻译)**:
  - **I18n 的翻译和多语言字典同步只有用户显式手动触发才能执行**。
  - 严禁未经用户明确下达翻译指令（如“同步多语言”、“更新 i18n”、“做国际化”、“翻译文案”）就在修复 bug 或调整 UI 时擅自修改 `Sources/I18n.swift`、添加多语种字典条目或进行多语言机翻。
* **Daily Development / Fast Iteration Rule**:
  - 日常修复与界面微调中，优先使用直观文案或现有既有字段；界面临时文案直接使用内联字符串字面量（`Text("...")`、`Label("...")`）。
* **When Explicitly Commanded by User**:
  - 当且仅当用户显式下达国际化命令时，方可批量准备所有语言（`.en`, `.zhHans`, `.zhHant` 等），并在单次原子批处理中修改（或通过 `python3 scripts/update_i18n.py`），严禁碎裂化 4-way 切片式编辑。

---

## 6. Documentation & Version Control Throttling

* **Post-Bugfix Documentation Synchronization (Continuous Learning)**:
  - After completing each bug fix or resolving a system/UI constraint, the agent **MUST** concisely record the core lesson, root cause pitfall, or architectural rule in `AGENTS.md` (e.g. under Lessons Learned, Build Protocols, or Architecture) to preserve knowledge across future development turns.
* **Inheritance & Architecture Docs**: 
  - Do NOT rewrite or re-export `PROJECT_INHERITANCE_GUIDE.md` or large summary documents for minor UI tweaks or single-property additions.
  - Only update backlog items upon full completion of a major milestone (e.g. Backlog #2, Backlog #3).
* **Git Hygiene**:
  - Avoid redundant polling commands (e.g. running `git status -s` multiple times consecutively without edits).
  - Perform clean, single-point commits only when a feature is functionally complete and verified.

---

## 7. Licensing & Commercial Policy

* **Dual-Licensing Model**:
  * Open-source under **GNU AGPLv3**. Any fork or network service utilizing this code must remain AGPLv3.
  * Proprietary, closed-source bundling, white-labeling, or SaaS deployment requires a separate commercial license.
* **Documentation & Attribution**:
  * Preserve `LICENSE`, `COMMERCIAL.md`, and `TRADEMARK.md` at repository root.
  * Preserve the "About Task Cleaner" dialog (`showAboutDialog()`) presenting version `0.1.0`, copyright notice `Copyright (c) 2026 DonJone. All rights reserved.`, and repository links.
