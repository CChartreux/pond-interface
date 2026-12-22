pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import ".." as Shell

// A third direction for niri: each display has layers of workspaces, one behind
// the other. Niri itself only knows one list of workspaces per display, so this
// remembers which layer each belongs to and keeps navigation inside the layer.
Singleton {
  id: root
  readonly property int count: 3
  // Workspace id -> layer, 0 being the front. An empty workspace that is not
  // shown has none: the next layer to need one takes it.
  property var assigned: ({})
  property var current: ({}) // Output -> the layer it shows.
  property var filled: ({}) // Output -> the layers with windows.
  property var _recent: ({}) // Output and layer -> the workspace last shown.
  property var _pending: ({}) // Assignments niri has yet to act on.
  signal switched(string outputName)

  function currentOn(outputName) { return current[outputName] ?? 0; }
  function shows(workspace) {
    return (assigned[workspace.id] ?? currentOn(workspace.output)) === currentOn(workspace.output);
  }
  // Whether layers are in use here at all.
  function usedOn(outputName) {
    return currentOn(outputName) > 0 || (filled[outputName] ?? []).some(layer => layer > 0);
  }
  function _occupied(workspace) { return !!workspace.hasWindows || (workspace.activeWindowId ?? null) !== null; }

  function update(workspaces) {
    const nextAssigned = {}, nextCurrent = Object.assign({}, current), nextFilled = {};
    const layerOf = w => _pending[w.id] ?? assigned[w.id] ?? nextCurrent[w.output] ?? 0;
    for (const w of workspaces) {
      if (!w.isActive) continue;
      nextAssigned[w.id] = nextCurrent[w.output] = layerOf(w);
      _recent[w.output + "/" + nextAssigned[w.id]] = w.id;
    }
    for (const w of workspaces) {
      if (!w.isActive && (_occupied(w) || w.name || w.id in _pending)) nextAssigned[w.id] = layerOf(w);
      if (!_occupied(w)) continue;
      const layers = nextFilled[w.output] = nextFilled[w.output] ?? [];
      if (!layers.includes(nextAssigned[w.id])) layers.push(nextAssigned[w.id]);
    }
    const changed = Object.keys(nextCurrent).filter(name => currentOn(name) !== nextCurrent[name]);
    const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
    const save = !same(assigned, nextAssigned) || !same(current, nextCurrent);
    if (!same(assigned, nextAssigned)) assigned = nextAssigned;
    if (!same(filled, nextFilled)) filled = nextFilled;
    if (!same(current, nextCurrent)) current = nextCurrent;
    if (save) file.setText(JSON.stringify({assigned: assigned, current: current, recent: _recent}));
    for (const name of changed) switched(name);
  }

  function _on(outputName) { return Shell.NiriMsg.workspaces.filter(w => w.output === outputName); }
  // The empty workspace niri keeps at the end, unless it is the one shown.
  function _spare(outputName) { return _on(outputName).filter(w => !_occupied(w) && !w.isActive && !w.name).pop(); }

  // The workspaces of the layer shown, ending with an empty one like niri's own.
  function workspacesOn(outputName) {
    const spare = _spare(outputName);
    const own = _on(outputName).filter(w => w !== spare && assigned[w.id] === currentOn(outputName));
    if (spare && (!own.length || _occupied(own[own.length - 1]))) own.push(spare);
    return own;
  }

  // Show a layer of the focused display, taking the focused column along if asked.
  function go(layer, move) {
    const output = Shell.NiriMsg.focusedOutputName;
    if (Shell.NiriMsg.dragOrigin || _switch || layer < 0 || layer >= count || layer === currentOn(output)) return;
    const own = _on(output).filter(w => _occupied(w) && assigned[w.id] === layer);
    const active = _on(output).find(w => w.isActive);
    if (move && !(active && _occupied(active))) return;
    const target = own.find(w => w.id === _recent[output + "/" + layer]) ?? own[0] ?? _spare(output);
    if (!target) {
      // Already on the only empty workspace, so it changes layer instead.
      if (active && !_occupied(active)) _expect(active.id, layer);
      Shell.NiriMsg.refresh();
      return;
    }
    const reference = { Id: target.id };
    const action = move ? { MoveColumnToWorkspace: { reference: reference, focus: true } }
        : { FocusWorkspace: { reference: reference } };
    _switch = () => {
      _expect(target.id, layer);
      Shell.NiriMsg.act([action], move ? target.id : null);
    };
    // Fade between layers. Niri would slide past the workspaces in between.
    // While one fade is still running, its cover hides this switch too.
    if (fading === output) commit();
    else { fading = output; giveUp.restart(); }
  }
  property string fading: "" // The output that is fading to another layer.
  property var _switch: null
  function commit() {
    giveUp.stop();
    const action = _switch;
    _switch = null;
    if (action) action();
  }
  // Switch even if the display has nothing to fade with.
  Timer { id: giveUp; interval: 150; onTriggered: { root.commit(); root.fading = ""; } }
  function step(offset, move) { go(currentOn(Shell.NiriMsg.focusedOutputName) + offset, move); }
  function _expect(id, layer) {
    _pending = Object.assign({}, _pending, {[id]: layer});
    settle.restart();
  }
  Timer { id: settle; interval: 1000; onTriggered: { root._pending = ({}); Shell.NiriMsg.refresh(); } }

  // Run one of niri's workspace actions, by the name used in its keybinds, but
  // stay inside the layer shown.
  function run(command) {
    const [name, number] = command.trim().split(/\s+/);
    const match = /^(focus|move)-(?:(window)-)?(?:(column)-to-)?(?:(up|down)-)?(?:or-)?(?:to-)?workspace(?:-(up|down))?$/.exec(name);
    const index = parseInt(number);
    if (!match || !(match[5] || index > 0)) { console.warn("Layers: unknown action", command); return; }
    const move = match[1] === "move", down = match[5] === "down";
    const output = Shell.NiriMsg.focusedOutputName;
    if (_on(output).every(w => shows(w))) {
      // One layer in use: exactly what niri does.
      const args = index > 0 ? { reference: { Index: index } } : {};
      if (move && match[3]) args.focus = true;
      const action = name.split("-").map(word => word.charAt(0).toUpperCase() + word.slice(1)).join("");
      Shell.NiriMsg.act([{[action]: args}]);
      return;
    }
    if (match[2] && Shell.NiriMsg.hasNeighbour(down ? 1 : -1)) {
      Shell.NiriMsg.act([{[(move ? "MoveWindow" : "FocusWindow") + (down ? "Down" : "Up")]: {}}]);
      return;
    }
    const list = workspacesOn(output);
    const target = index > 0 ? list[Math.min(index, list.length) - 1]
        : list[list.findIndex(w => w.isActive) + (down ? 1 : -1)];
    if (!target || target.isActive) return;
    _expect(target.id, currentOn(output));
    const reference = { Id: target.id };
    if (!move) Shell.NiriMsg.act([{ FocusWorkspace: { reference: reference } }]);
    else if (match[3]) Shell.NiriMsg.act([{ MoveColumnToWorkspace: { reference: reference, focus: true } }], target.id);
    else Shell.NiriMsg.act([{ MoveWindowToWorkspace: { window_id: null, reference: reference, focus: true } }], target.id);
  }

  IpcHandler {
    target: "layers"
    // The reply tells a keybind that it need not fall back to niri's own action.
    function run(action: string): string { root.run(action); return "ok"; }
    function deeper(): void { root.step(1, false); }
    function forward(): void { root.step(-1, false); }
    function moveDeeper(): void { root.step(1, true); }
    function moveForward(): void { root.step(-1, true); }
    function status(): string {
      return JSON.stringify({assigned: root.assigned, current: root.current, filled: root.filled});
    }
  }

  // Workspace ids last as long as niri does, so neither does this file outlive it.
  FileView {
    id: file
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/pond-layers-"
        + String(Quickshell.env("NIRI_SOCKET") || "").split("/").pop() + ".json"
    blockLoading: true
    printErrors: false
  }
  Component.onCompleted: {
    try {
      const saved = JSON.parse(file.text());
      assigned = saved.assigned; current = saved.current; _recent = saved.recent;
    } catch (e) {} // Nothing saved yet.
  }
}
