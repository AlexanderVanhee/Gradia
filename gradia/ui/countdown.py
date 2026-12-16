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

import gettext

from collections.abc import Callable
from typing import Optional

from gi.repository import Adw, Gdk, Gio, GLib, Gtk

from gradia.backend.logger import Logger
from gradia.constants import app_id, localedir  # pyright: ignore

NOTIFICATION_ID = "screenshot-countdown"
NOTIFY_NAME = "org.freedesktop.Notifications"
NOTIFY_PATH = "/org/freedesktop/Notifications"
CANCEL_ACTION = "cancel-screenshot"
# Stateful application action holding the remaining seconds, 0 when idle.
# GApplication exports it on D-Bus, so the desktop (for example a shell
# extension) can draw its own countdown.
STATE_ACTION = "screenshot-countdown"

# Time the compositor needs to remove the countdown from the screen
# before the screenshot is taken, in milliseconds.
SETTLE_MS = {"window": 300, "notification": 500, "none": 150}

translation = gettext.translation("gradia", localedir, fallback=True)
logger = Logger()


class ScreenshotCountdown:
    """
    Waits a number of seconds before a screenshot and shows the remaining
    time in a small window or a notification.
    """

    _current: Optional["ScreenshotCountdown"] = None

    def __init__(
        self,
        app: Gtk.Application,
        seconds: int,
        mode: str,
        on_finished: Callable[[], None],
        on_cancelled: Callable[[], None],
    ) -> None:
        self.app = app
        self.remaining = seconds
        self.mode = mode if mode in SETTLE_MS else "window"
        self.on_finished = on_finished
        self.on_cancelled = on_cancelled

        self._source_id = 0
        self._window: Optional[Adw.Window] = None
        self._notification_id = 0
        self._bus: Optional[Gio.DBusConnection] = None
        self._signal_id = 0
        self._label: Optional[Gtk.Label] = None

    @classmethod
    def is_running(cls) -> bool:
        return cls._current is not None

    @classmethod
    def register_actions(cls, app: Gtk.Application) -> None:
        action = Gio.SimpleAction.new(CANCEL_ACTION, None)
        action.connect("activate", lambda *_: cls._current and cls._current.cancel())
        app.add_action(action)
        app.add_action(Gio.SimpleAction.new_stateful(
            STATE_ACTION, None, GLib.Variant.new_int32(0)
        ))

    def start(self) -> None:
        ScreenshotCountdown._current = self

        if self.mode == "window":
            self._create_window()

        self._update()
        self._source_id = GLib.timeout_add(1000, self._tick)

    def cancel(self) -> None:
        if ScreenshotCountdown._current is not self:
            return

        if self._source_id:
            GLib.source_remove(self._source_id)
            self._source_id = 0

        self._remove_indicator()
        self._publish(0)
        ScreenshotCountdown._current = None
        self.on_cancelled()

    def _tick(self) -> bool:
        self.remaining -= 1

        if self.remaining > 0:
            self._update()
            return GLib.SOURCE_CONTINUE

        self._publish(0)
        self._remove_indicator()
        self._source_id = GLib.timeout_add(SETTLE_MS[self.mode], self._finish)
        return GLib.SOURCE_REMOVE

    def _finish(self) -> bool:
        self._source_id = 0
        ScreenshotCountdown._current = None
        self.on_finished()
        return GLib.SOURCE_REMOVE

    def _publish(self, seconds: int) -> None:
        action = self.app.lookup_action(STATE_ACTION)
        if action:
            action.change_state(GLib.Variant.new_int32(seconds))

    def _update(self) -> None:
        self._publish(self.remaining)

        if self._label:
            self._label.set_label(str(self.remaining))
        elif self.mode == "notification":
            self._notify()

    def _notify(self) -> None:
        """
        Show or update the notification. GNOME Shell rebuilds notifications
        sent through GApplication on every update, which flickers, so the
        freedesktop interface is used, which updates them in place. A sandbox
        without access to it gets one notification that is not updated.
        """
        title = translation.ngettext(
            "Screenshot in {seconds} second",
            "Screenshot in {seconds} seconds",
            self.remaining,
        ).format(seconds=self.remaining)

        if self._bus is False:
            return

        try:
            if self._bus is None:
                self._bus = Gio.bus_get_sync(Gio.BusType.SESSION)
                self._signal_id = self._bus.signal_subscribe(
                    None, NOTIFY_NAME, "ActionInvoked", NOTIFY_PATH, None,
                    Gio.DBusSignalFlags.NONE, self._on_notification_action,
                )

            parameters = GLib.Variant("(susssasa{sv}i)", (
                "Gradia",
                self._notification_id,
                app_id,
                title,
                "",
                ["cancel", _("Cancel"), "default", ""],
                {
                    "desktop-entry": GLib.Variant("s", app_id),
                    "transient": GLib.Variant("b", True),
                },
                -1,
            ))
            self._notification_id = self._bus.call_sync(
                NOTIFY_NAME, NOTIFY_PATH, NOTIFY_NAME, "Notify", parameters,
                GLib.VariantType("(u)"), Gio.DBusCallFlags.NONE, 1000, None,
            ).unpack()[0]
        except GLib.Error as e:
            logger.info(f"Falling back to a static notification: {e.message}")
            self._unsubscribe()
            self._bus = False

            notification = Gio.Notification.new(title)
            notification.set_priority(Gio.NotificationPriority.HIGH)
            notification.add_button(_("Cancel"), f"app.{CANCEL_ACTION}")
            # Clicking the notification itself must not open a new window.
            notification.set_default_action(f"app.{CANCEL_ACTION}")
            self.app.send_notification(NOTIFICATION_ID, notification)

    def _on_notification_action(self, _bus, _sender, _path, _iface, _signal, parameters) -> None:
        if parameters.unpack()[0] == self._notification_id:
            self.cancel()

    def _unsubscribe(self) -> None:
        if self._bus and self._signal_id:
            self._bus.signal_unsubscribe(self._signal_id)
            self._signal_id = 0

    def _close_notification(self) -> None:
        if self._bus and self._notification_id:
            self._bus.call(
                NOTIFY_NAME, NOTIFY_PATH, NOTIFY_NAME, "CloseNotification",
                GLib.Variant("(u)", (self._notification_id,)),
                None, Gio.DBusCallFlags.NONE, -1, None, None,
            )
            self._notification_id = 0
        elif self._bus is False:
            self.app.withdraw_notification(NOTIFICATION_ID)
        self._unsubscribe()

    def _create_window(self) -> None:
        self._label = Gtk.Label(css_classes=["title-1", "numeric", "countdown-number"])

        cancel_button = Gtk.Button(
            label=_("Cancel"),
            halign=Gtk.Align.CENTER,
            css_classes=["pill"],
        )
        cancel_button.connect("clicked", lambda *_: self.cancel())

        box = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL,
            spacing=12,
            margin_bottom=18,
            margin_start=18,
            margin_end=18,
        )
        box.append(self._label)
        box.append(cancel_button)

        header = Adw.HeaderBar()
        toolbar_view = Adw.ToolbarView(content=box)
        toolbar_view.add_top_bar(header)

        self._window = Adw.Window(
            application=self.app,
            title=_("Screenshot"),
            content=toolbar_view,
            default_width=240,
            resizable=False,
        )
        self._window.connect("close-request", self._on_close_request)

        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key_pressed)
        self._window.add_controller(keys)

        self._window.present()

    def _on_close_request(self, _window: Adw.Window) -> bool:
        self.cancel()
        return True

    def _on_key_pressed(self, _controller, keyval: int, _keycode: int, _state) -> bool:
        if keyval == Gdk.KEY_Escape:
            self.cancel()
            return True
        return False

    def _remove_indicator(self) -> None:
        if self._window:
            self._window.destroy()
            self._window = None
            self._label = None

        if self.mode == "notification":
            self._close_notification()
