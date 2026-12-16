# Copyright (C) 2026 Christoph Langner
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# SPDX-License-Identifier: GPL-3.0-or-later

from gi.repository import Adw, GObject, Gtk

from gradia.backend.settings import Settings

PRESETS = (3, 5, 10)


class ScreenshotButton(Adw.Bin):
    """
    Button to take a screenshot. The arrow next to it switches the timer
    on and off and sets its duration, without opening the preferences.
    With a label it is the pill button of the welcome page, without one
    the icon button of a header bar.
    """

    __gtype_name__ = "GradiaScreenshotButton"

    label = GObject.Property(type=str, default="")

    def __init__(self, **kwargs) -> None:
        super().__init__(**kwargs)
        self.settings = Settings()

        switch_row = Adw.SwitchRow(title=_("Timer"))
        self.settings.bind_switch(switch_row, "screenshot-timer")

        delay_row = Adw.SpinRow(
            title=_("Seconds"),
            adjustment=Gtk.Adjustment(lower=1, upper=60, step_increment=1, page_increment=5),
        )
        self.settings.bind_screenshot_delay(delay_row)

        rows = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE, css_classes=["boxed-list"])
        rows.append(switch_row)
        rows.append(delay_row)

        presets = Gtk.Box(css_classes=["linked"], homogeneous=True)
        for seconds in PRESETS:
            button = Gtk.Button(label=_("{seconds} s").format(seconds=seconds))
            button.connect("clicked", self._on_preset_clicked, seconds)
            presets.append(button)

        box = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL,
            spacing=12,
            margin_top=6,
            margin_bottom=6,
            margin_start=6,
            margin_end=6,
            width_request=240,
        )
        box.append(rows)
        box.append(presets)

        self.popover = Gtk.Popover(child=box)
        self.button = Adw.SplitButton(
            popover=self.popover,
            action_name="win.screenshot",
            dropdown_tooltip=_("Screenshot Timer"),
        )
        self.set_child(self.button)

        self.settings.connect_changed("screenshot-timer", self._update_button)
        self.settings.connect_changed("screenshot-delay", self._update_button)
        self.connect("notify::label", self._update_button)
        self._update_button()

    def _on_preset_clicked(self, _button: Gtk.Button, seconds: int) -> None:
        self.settings.screenshot_delay = seconds
        self.settings.screenshot_timer = True
        self.popover.popdown()

    def _update_button(self, *_args) -> None:
        seconds = None
        if self.settings.screenshot_timer:
            seconds = _("{seconds} s").format(seconds=self.settings.screenshot_delay)

        if self.label:
            self.button.set_css_classes(["pill", "suggested-action"])
            label = self.label
            if seconds:
                label = f"{label}  ({seconds})"
            self.button.set_label(label)
            self.button.set_use_underline(True)
        else:
            # A header bar has little room: the icon alone shows the timer.
            self.button.set_icon_name("alarm-symbolic" if seconds else "screenshooter-symbolic")
            self.button.set_tooltip_text(
                _("Take a Screenshot ({duration})").format(duration=seconds)
                if seconds else _("Take a Screenshot"))
