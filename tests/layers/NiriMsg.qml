pragma Singleton
import QtQuick
import "layers" as Layers

// Stands in for shell/NiriMsg.qml with a small model of niri: every display
// ends with one empty workspace, and others vanish once empty and left.
QtObject {
  id: root
  property var workspaces: []
  property string focusedOutputName: "A"
  property var dragOrigin: null
  property bool neighbour: false
  property var log: [] // Actions received, oldest first.
  property var _outputs: ({}) // Output -> {active, list: [{id, windows}]}
  property int _nextId: 1

  function reset(outputs) {
    _outputs = {}; _nextId = 1; log = []; neighbour = false; dragOrigin = null; focusedOutputName = outputs[0];
    for (const name of outputs) _outputs[name] = { active: 0, list: [] };
    _settle();
    for (const name of outputs) _outputs[name].active = _outputs[name].list[0].id;
    refresh();
  }
  function hasNeighbour() { return neighbour; }
  function open(window) { _active().windows.push(window); _settle(); refresh(); }
  function close(window) {
    for (const name in _outputs) for (const w of _outputs[name].list) w.windows = w.windows.filter(x => x !== window);
    _settle(); refresh();
  }
  function active() { return _active(); }
  function _all() { return [].concat(...Object.values(_outputs).map(o => o.list)); }
  function windows() { return [].concat(..._all().map(w => w.windows)).sort(); }
  function workspaceOf(window) {
    return _all().find(w => w.windows.includes(window))?.id;
  }

  function act(actions) {
    for (const action of actions) {
      const [name, args] = Object.entries(action)[0];
      log.push(name);
      const display = _outputs[focusedOutputName], from = _active();
      const at = display.list.indexOf(from);
      const reference = args.reference;
      const target = !reference ? display.list[at + (/Up$/.test(name) ? -1 : 1)]
          : reference.Id !== undefined ? display.list.find(w => w.id === reference.Id)
          : display.list[Math.min(reference.Index, display.list.length) - 1];
      if (/^(Move|Focus)Window(Up|Down)$/.test(name) || !target) continue;
      if (name.startsWith("Move") && from.windows.length) target.windows.push(from.windows.pop());
      else if (name.startsWith("Move")) continue;
      display.active = target.id;
    }
    _settle(); refresh();
  }
  function refresh() {
    const list = [];
    for (const name in _outputs) _outputs[name].list.forEach((w, i) => list.push({
      id: w.id, idx: i + 1, name: "", output: name, activeWindowId: w.windows.length ? 1 : null,
      hasWindows: w.windows.length > 0, isActive: w.id === _outputs[name].active,
      isFocused: w.id === _outputs[name].active && name === focusedOutputName
    }));
    workspaces = list;
    Layers.State.update(list);
  }
  function _active() { const o = _outputs[focusedOutputName]; return o.list.find(w => w.id === o.active); }
  function _settle() {
    for (const name in _outputs) {
      const o = _outputs[name];
      o.list = o.list.filter((w, i) => w.windows.length || w.id === o.active || i === o.list.length - 1);
      if (!o.list.length || o.list[o.list.length - 1].windows.length) o.list.push({ id: _nextId++, windows: [] });
    }
  }
}
