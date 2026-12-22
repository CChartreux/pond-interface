import QtQuick
import Quickshell
import "layers" as Layers

// Runs the real shell/layers/State.qml against the model in NiriMsg.qml.
// tests/test_layers.py puts the files together and reads the results.
ShellRoot {
  id: root
  readonly property var layers: Layers.State
  readonly property var niri: NiriMsg
  property int failures: 0

  function check(what, actual, expected) {
    if (JSON.stringify(actual) === JSON.stringify(expected)) return;
    failures++;
    console.warn("FAIL " + what + ": got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected));
  }
  function start(outputs) {
    layers.assigned = {}; layers.current = {}; layers.filled = {};
    layers._recent = {}; layers._pending = {}; layers._switch = null; layers.fading = "";
    niri.reset(outputs ?? ["A"]);
  }
  // Switch layers the way Fade.qml does, without waiting for the animation.
  function step(offset, move) { layers.step(offset, !!move); layers.commit(); layers.fading = ""; }
  function layer() { return layers.currentOn(niri.focusedOutputName); }
  function here() { return niri.active().windows; }

  readonly property var tests: ({
    "one layer passes niri's own actions through": () => {
      niri.open("a");
      const names = { "focus-workspace-down": "FocusWorkspaceDown", "focus-window-or-workspace-up": "FocusWindowOrWorkspaceUp",
        "move-window-down-or-to-workspace-down": "MoveWindowDownOrToWorkspaceDown",
        "move-column-to-workspace-up": "MoveColumnToWorkspaceUp", "focus-workspace 2": "FocusWorkspace",
        "move-column-to-workspace 1": "MoveColumnToWorkspace" };
      for (const command in names) { niri.log = []; layers.run(command); check(command, niri.log, [names[command]]); }
    },
    "unknown actions do nothing": () => {
      for (const command of ["bogus", "focus-workspace", "focus-workspace x", "close-window", ""]) layers.run(command);
      check("log", niri.log, []);
    },
    "layers stop at both ends": () => {
      step(-1); check("front", layer(), 0);
      for (let i = 0; i < 5; i++) step(1);
      check("back", layer(), layers.count - 1);
    },
    "an empty display changes layer in place": () => { step(1); check("layer", layer(), 1); check("log", niri.log, []); },
    "each layer returns to the workspace last used": () => {
      niri.open("a1"); layers.run("focus-workspace-down"); niri.open("a2");
      step(1); niri.open("b1"); step(-1);
      check("front", here(), ["a2"]);
      step(1); check("behind", here(), ["b1"]);
    },
    "moving up and down stays in the layer": () => {
      niri.open("a1"); step(1); niri.open("b1"); step(-1);
      layers.run("focus-workspace-down"); niri.open("a2");
      layers.run("focus-workspace-up"); check("up", here(), ["a1"]);
      layers.run("focus-workspace-down"); check("down skips b1", here(), ["a2"]);
      layers.run("focus-workspace-down"); check("empty end", here(), []); check("same layer", layer(), 0);
    },
    "numbers count within the layer": () => {
      niri.open("a1"); step(1); niri.open("b1"); layers.run("focus-workspace-down"); niri.open("b2");
      layers.run("focus-workspace 1"); check("1", here(), ["b1"]);
      layers.run("focus-workspace 2"); check("2", here(), ["b2"]);
      layers.run("focus-workspace 9"); check("9 is the empty end", here(), []); check("layer", layer(), 1);
    },
    "stacked windows come before workspaces": () => {
      niri.open("a1"); step(1); niri.open("b1"); niri.log = []; niri.neighbour = true;
      layers.run("focus-window-or-workspace-down"); layers.run("move-window-up-or-to-workspace-up");
      check("log", niri.log, ["FocusWindowDown", "MoveWindowUp"]);
    },
    "a column can be taken along": () => {
      niri.open("a1"); niri.open("a2"); step(1, true);
      check("layer", layer(), 1); check("moved", here(), ["a2"]);
      step(-1); check("left behind", here(), ["a1"]);
    },
    "a column moves right after visiting the empty end": () => {
      niri.open("a1"); step(1); niri.open("b1"); step(-1);
      layers.run("focus-workspace 9"); layers.run("focus-workspace 1");
      step(1); step(1, true); // To a layer that is still empty.
      check("layer", layer(), 2); check("moved", here(), ["b1"]);
    },
    "nothing to take along means no move": () => { niri.open("a"); step(1); step(1, true); check("layer", layer(), 1); },
    "displays have their own layers": () => {
      start(["A", "B"]); niri.open("a"); step(1);
      niri.focusedOutputName = "B"; niri.refresh();
      check("B", layer(), 0); check("A", layers.currentOn("A"), 1);
    },
    "layers are in use only once something is behind": () => {
      niri.open("a"); check("before", layers.usedOn("A"), false);
      step(1); check("behind", layers.usedOn("A"), true);
      step(-1); check("left empty", layers.usedOn("A"), false);
      step(1); niri.open("b"); step(-1); check("filled", layers.usedOn("A"), true);
    },
    "a drag blocks switching": () => { niri.open("a"); niri.dragOrigin = {}; step(1); check("layer", layer(), 0); },
    "a second switch waits for the first": () => {
      niri.open("a"); layers.step(1, false); layers.step(1, false); layers.commit();
      check("one step", layer(), 1);
    },
    "switches during a fade need no second fade": () => {
      niri.open("a"); layers.step(1, false); layers.commit(); niri.open("b");
      check("still fading", layers.fading, "A");
      layers.step(1, false); check("at once", layer(), 2);
    },
    "random use loses no window and keeps to the layer": () => {
      let seed = 7;
      const random = n => (seed = (seed * 1103515245 + 12345) % 2147483648, Math.floor(seed / 65536) % n);
      const moves = ["focus-workspace-up", "focus-workspace-down", "focus-window-or-workspace-up", "move-column-to-workspace-down",
        "move-window-up-or-to-workspace-up", "focus-workspace 2", "move-column-to-workspace 3", "focus-workspace 9"];
      const layerOf = {}, open = [];
      for (let i = 0; i < 4000 && failures === 0; i++) {
        const before = layer(), choice = random(10);
        let what;
        if (choice === 0 && open.length < 12) { what = "open"; const w = "w" + i; open.push(w); niri.open(w); layerOf[w] = before; }
        else if (choice === 1 && open.length) { what = "close"; const w = open.splice(random(open.length), 1)[0]; niri.close(w); delete layerOf[w]; }
        else if (choice < 5) {
          const offset = random(2) ? 1 : -1, move = choice === 4, taken = move ? here()[here().length - 1] : undefined;
          what = "step " + offset + " " + move; step(offset, move);
          const wanted = Math.max(0, Math.min(layers.count - 1, before + offset));
          check(i + " " + what, layer(), move && !taken ? before : wanted);
          if (taken) layerOf[taken] = layer();
        } else { what = moves[random(moves.length)]; layers.run(what); check(i + " " + what + " keeps the layer", layer(), before); }
        check(i + " " + what + " windows", niri.windows(), open.slice().sort());
        for (const w of open) check(i + " " + what + " layer of " + w, layers.assigned[niri.workspaceOf(w)], layerOf[w]);
        if (random(4) === 0) { layers._pending = {}; niri.refresh(); } // The settle timer, at any moment.
      }
    }
  })

  Timer {
    interval: 1; running: true
    onTriggered: {
      for (const name in root.tests) {
        const before = root.failures;
        root.start();
        try { root.tests[name](); } catch (e) { root.failures++; console.warn("FAIL " + name + ": " + e); }
        console.info((root.failures === before ? "PASS " : "FAILED ") + name);
      }
      console.info("DONE " + Object.keys(root.tests).length + " tests, " + root.failures + " failures");
      Qt.quit();
    }
  }
}
