#!/usr/bin/env python3
"""
OpenLane + Sky130 — UART Control Panel
A small GTK4 desktop app so the whole RTL -> GDS flow can be driven by clicks.

Run:  python3 openlane_gui.py
"""
import csv
import os
import subprocess
import threading
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk  # noqa: E402


PROJECT = Path(__file__).resolve().parent.parent
ENV = os.environ.copy()
ENV["PATH"] = ":".join(
    [
        str(Path.home() / ".nix-profile/bin"),
        str(Path.home() / ".local/bin"),
        "/nix/var/nix/profiles/default/bin",
        ENV.get("PATH", "/usr/local/bin:/usr/bin:/bin"),
    ]
)


def latest_gds():
    gds = sorted(
        (PROJECT / "runs").glob("RUN_*/final/gds/*.gds"),
        key=lambda p: p.stat().st_mtime,
    )
    return gds[-1] if gds else None


def latest_metrics():
    runs = sorted(
        (PROJECT / "runs").glob("RUN_*/final/metrics.csv"),
        key=lambda p: p.stat().st_mtime,
    )
    return runs[-1] if runs else None


class ControlPanel(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="OpenLane + Sky130 — UART Control Panel")
        self.set_default_size(980, 640)
        self.busy = False
        self.busy_buttons = []
        self.metrics_window = None

        header = Gtk.HeaderBar()
        self.set_titlebar(header)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        for side in ("top", "bottom", "start", "end"):
            getattr(root, f"set_margin_{side}")(12)
        self.set_child(root)

        # --- title ---------------------------------------------------------
        title = Gtk.Label()
        title.set_markup(
            "<span size='x-large' weight='bold'>UART · RTL → GDS</span>\n"
            "<span size='small'>OpenLane 2 + SkyWater Sky130 PDK</span>"
        )
        title.set_halign(Gtk.Align.START)
        root.append(title)

        # --- buttons -------------------------------------------------------
        grid = Gtk.Grid(column_spacing=8, row_spacing=8)
        grid.set_column_homogeneous(True)
        root.append(grid)

        def add_button(label, tooltip, handler, col, row, css=None):
            b = Gtk.Button(label=label)
            b.set_tooltip_text(tooltip)
            b.set_size_request(-1, 48)
            if css:
                b.add_css_class(css)
            b.connect("clicked", handler)
            grid.attach(b, col, row, 1, 1)
            return b

        self.btn_sim = add_button(
            "▶  Simulate",
            "Compile and run the UART testbench with Icarus Verilog",
            self.on_simulate,
            0, 0,
        )
        self.btn_wave = add_button(
            "〰  Waveform",
            "Open the simulation waveform in GTKWave",
            self.on_waveform,
            1, 0,
        )
        self.btn_flow = add_button(
            "⚙  Run RTL → GDS",
            "Run the full OpenLane 2 flow on Sky130 (takes a few minutes)",
            self.on_flow,
            2, 0,
        )
        self.btn_layout = add_button(
            "▦  View Layout",
            "Open the finished GDS layout in KLayout",
            self.on_layout,
            0, 1,
        )
        self.btn_metrics = add_button(
            "📊  Results / Metrics",
            "Show area, timing, power, DRC and LVS results",
            self.on_metrics,
            1, 1,
        )
        self.btn_folder = add_button(
            "📁  Results Folder",
            "Open the run output folder in the file manager",
            self.on_folder,
            2, 1,
        )
        self.busy_buttons = [self.btn_sim, self.btn_flow]

        # --- status row ----------------------------------------------------
        status_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.spinner = Gtk.Spinner()
        status_row.append(self.spinner)
        self.status = Gtk.Label(label="Ready.")
        self.status.set_halign(Gtk.Align.START)
        self.status.set_hexpand(True)
        status_row.append(self.status)
        clear = Gtk.Button(label="Clear log")
        clear.connect("clicked", lambda *_: self.clear_log())
        status_row.append(clear)
        root.append(status_row)

        # --- log -----------------------------------------------------------
        self.textview = Gtk.TextView()
        self.textview.set_editable(False)
        self.textview.set_monospace(True)
        self.textview.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        scroller = Gtk.ScrolledWindow()
        scroller.set_vexpand(True)
        scroller.set_child(self.textview)
        scroller.add_css_class("view")
        root.append(scroller)

        self.append(
            f"Project: {PROJECT}\n"
            "Click a button above — no terminal needed.\n"
            "First run of “RTL → GDS” may take a few minutes.\n"
        )
        self.refresh_state()

    # ------------------------------------------------------------------ log
    def append(self, text):
        GLib.idle_add(self._append_idle, text)

    def _append_idle(self, text):
        buf = self.textview.get_buffer()
        buf.insert(buf.get_end_iter(), text)
        buf.place_cursor(buf.get_end_iter())
        it = buf.get_end_iter()
        self.textview.scroll_to_iter(it, 0.0, False, 0.0, 0.0)
        return False

    def clear_log(self):
        self.textview.get_buffer().set_text("")

    def set_status(self, text):
        GLib.idle_add(self.status.set_text, text)

    def refresh_state(self):
        gds = latest_gds()
        if gds:
            self.btn_layout.set_sensitive(True)
            self.btn_metrics.set_sensitive(latest_metrics() is not None)
            self.set_status(
                f"Ready. Latest layout: {gds.parent.parent.parent.name} "
                f"({gds.stat().st_size // 1024} KB)"
            )
        else:
            self.btn_layout.set_sensitive(False)
            self.btn_metrics.set_sensitive(False)
            self.set_status("Ready. No GDS yet — click “Run RTL → GDS”.")

    # --------------------------------------------------------------- worker
    def run_commands(self, label, commands, on_success=None):
        if self.busy:
            return
        self.busy = True
        for b in self.busy_buttons:
            b.set_sensitive(False)
        self.spinner.start()
        self.set_status(f"{label} …")
        self.append(f"\n══════ {label} ══════\n")
        threading.Thread(
            target=self._worker,
            args=(label, commands, on_success),
            daemon=True,
        ).start()

    def _worker(self, label, commands, on_success):
        ok = True
        for cmd in commands:
            self.append("$ " + " ".join(cmd) + "\n")
            try:
                proc = subprocess.Popen(
                    cmd,
                    cwd=str(PROJECT),
                    env=ENV,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                    text=True,
                    bufsize=1,
                )
                for line in proc.stdout:
                    self.append(line)
                rc = proc.wait()
            except Exception as exc:  # noqa: BLE001
                self.append(f"ERROR: {exc}\n")
                rc = -1
            if rc != 0:
                self.append(f"✖ Command failed (exit {rc}).\n")
                ok = False
                break
        GLib.idle_add(self._finish, label, ok, on_success)

    def _finish(self, label, ok, on_success):
        self.busy = False
        for b in self.busy_buttons:
            b.set_sensitive(True)
        self.spinner.stop()
        if ok:
            self.append(f"✔ {label} finished.\n")
            self.set_status(f"✔ {label} finished.")
            if on_success:
                on_success()
        else:
            self.append(f"✖ {label} stopped due to an error (see log above).\n")
            self.set_status(f"✖ {label} failed — see log.")
        self.refresh_state()
        return False

    # -------------------------------------------------------------- actions
    def on_simulate(self, *_):
        cmds = [
            [
                "iverilog", "-g2012", "-Wall", "-o", "sim.out", "-s", "tb_uart",
                "rtl/uart_top.v", "rtl/uart_tx.v", "rtl/uart_rx.v", "tb/tb_uart.v",
            ],
            ["vvp", "sim.out"],
        ]
        self.run_commands("Simulation", cmds)

    def on_flow(self, *_):
        self.run_commands("RTL → GDS (OpenLane 2 + Sky130)", [["openlane", "config.json"]])

    def on_waveform(self, *_):
        vcd = PROJECT / "tb_uart.vcd"
        if not vcd.exists():
            self.message("No waveform yet", "Run “Simulate” first.")
            return
        self.launch(["gtkwave", str(vcd)], "GTKWave")

    def on_layout(self, *_):
        gds = latest_gds()
        if not gds:
            self.message("No layout yet", "Click “Run RTL → GDS” first.")
            return
        self.launch(["klayout", str(gds)], "KLayout")

    def on_folder(self, *_):
        gds = latest_gds()
        folder = gds.parent.parent if gds else (PROJECT / "runs")
        self.launch(["xdg-open", str(folder)], "File manager")

    def on_metrics(self, *_):
        path = latest_metrics()
        if not path:
            self.message("No metrics yet", "Click “Run RTL → GDS” first.")
            return
        values = {}
        try:
            with open(path, newline="") as fh:
                for row in csv.reader(fh):
                    if len(row) >= 2:
                        values[row[0]] = row[-1]
        except OSError as exc:
            self.message("Cannot read metrics", str(exc))
            return

        def fmt(key, scale=1.0, unit=""):
            try:
                return f"{float(values[key]) * scale:,.4g}{unit}"
            except (KeyError, ValueError):
                return "—"

        rows = [
            ("Die area", fmt("design__die__area", 1, " µm²")),
            ("Standard cells", fmt("design__instance__count", 1, " cells")),
            ("Setup slack (worst)", fmt("timing__setup__ws", 1, " ns")),
            ("Hold slack (worst)", fmt("timing__hold__ws", 1, " ns")),
            ("Power (total)", fmt("power__total", 1000, " mW")),
            ("Magic DRC", fmt("magic__drc_error__count", 1, " errors")),
            ("KLayout DRC", fmt("klayout__drc_error__count", 1, " errors")),
            ("LVS", fmt("design__lvs_error__count", 1, " errors")),
            ("Antenna violations", fmt("route__antenna_violation__count", 1, " nets")),
        ]

        win = Gtk.Window(title="UART — Results / Metrics")
        win.set_transient_for(self)
        win.set_modal(True)
        win.set_default_size(460, -1)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        for side in ("top", "bottom", "start", "end"):
            getattr(box, f"set_margin_{side}")(16)
        head = Gtk.Label()
        head.set_markup("<b>Run metrics</b>")
        head.set_halign(Gtk.Align.START)
        box.append(head)
        source = Gtk.Label(label=str(path.relative_to(PROJECT)))
        source.add_css_class("dim-label")
        source.set_halign(Gtk.Align.START)
        box.append(source)
        grid = Gtk.Grid(column_spacing=18, row_spacing=6)
        for i, (name, value) in enumerate(rows):
            n = Gtk.Label(label=name)
            n.set_halign(Gtk.Align.START)
            n.set_hexpand(True)
            v = Gtk.Label()
            v.set_markup(f"<b>{value}</b>")
            v.set_halign(Gtk.Align.END)
            grid.attach(n, 0, i, 1, 1)
            grid.attach(v, 1, i, 1, 1)
        box.append(grid)
        btn = Gtk.Button(label="Close")
        btn.set_halign(Gtk.Align.END)
        btn.connect("clicked", lambda *_: win.close())
        box.append(btn)
        win.set_child(box)
        win.present()
        self.metrics_window = win

    # -------------------------------------------------------------- helpers
    def launch(self, cmd, name):
        try:
            subprocess.Popen(
                cmd,
                cwd=str(PROJECT),
                env=ENV,
                start_new_session=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            self.set_status(f"Opened {name}.")
        except Exception as exc:  # noqa: BLE001
            self.message(f"Cannot open {name}", str(exc))

    def message(self, title, text):
        dialog = Gtk.MessageDialog(
            transient_for=self,
            modal=True,
            message_type=Gtk.MessageType.INFO,
            buttons=Gtk.ButtonsType.OK,
            text=title,
        )
        dialog.set_detailed_text(text)
        dialog.connect("response", lambda d, *_: d.close())
        dialog.present()


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="org.rick.openlanecontrol")

    def do_activate(self):
        win = self.get_active_window() or ControlPanel(self)
        win.present()


if __name__ == "__main__":
    App().run(None)
