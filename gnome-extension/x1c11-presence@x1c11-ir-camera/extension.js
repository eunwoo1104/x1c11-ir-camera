// SPDX-License-Identifier: MIT
// Quick-settings toggle for x1c11-presenced. All it does is run the x1c11-presence
// command: "status --json" when the menu opens, and one command per click.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import {QuickMenuToggle, SystemIndicator} from 'resource:///org/gnome/shell/ui/quickSettings.js';

const CLI = '/usr/local/bin/x1c11-presence';
const ICON = 'view-reveal-symbolic';

const PresenceToggle = GObject.registerClass(
class PresenceToggle extends QuickMenuToggle {
    _init() {
        super._init({
            title: 'Presence',
            iconName: ICON,
            toggleMode: false,
        });
        this._cancellable = new Gio.Cancellable();
        this._syncing = false;

        this.menu.setHeader(ICON, 'Presence detection', 'Vision chip, no camera LED');
        this._lockItem = new PopupMenu.PopupSwitchMenuItem('Lock when I leave', false);
        this._dimItem = new PopupMenu.PopupSwitchMenuItem('Dim when I look away', false);
        this._wakeItem = new PopupMenu.PopupSwitchMenuItem('Wake when I return', false);
        // 'toggled' also fires when _show() sets the switches; only clicks are commands.
        this._lockItem.connect('toggled', (_item, on) => {
            if (!this._syncing)
                this._run(['lock', on ? 'on' : 'off']);
        });
        this._dimItem.connect('toggled', (_item, on) => {
            if (!this._syncing)
                this._run(['dim', on ? 'on' : 'off']);
        });
        this._wakeItem.connect('toggled', (_item, on) => {
            if (!this._syncing)
                this._run(['wake', on ? 'on' : 'off']);
        });
        this.menu.addMenuItem(this._lockItem);
        this.menu.addMenuItem(this._wakeItem);
        this.menu.addMenuItem(this._dimItem);
        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this._pause30 = this.menu.addAction('Pause for 30 minutes', () => this._run(['pause', '30']));
        this._pause60 = this.menu.addAction('Pause for 1 hour', () => this._run(['pause', '60']));
        this._resume = this.menu.addAction('Resume now', () => this._run(['resume']));

        this.connect('clicked', () => this._run([this.checked ? 'off' : 'on']));
        this.connect('destroy', () => this._cancellable.cancel());
        this.refresh();
    }

    refresh() {
        this._run(['status']);
    }

    _run(args) {
        let proc;
        try {
            proc = Gio.Subprocess.new([CLI, ...args, '--json'],
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch {
            this._show(null);
            return;
        }
        proc.communicate_utf8_async(null, this._cancellable, (p, res) => {
            let status = null;
            try {
                const [, stdout] = p.communicate_utf8_finish(res);
                status = JSON.parse(stdout);
            } catch (e) {
                if (e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                    return;
            }
            this._show(status?.ok ? status : null);
        });
    }

    _show(st) {
        const usable = st !== null;
        this.reactive = usable;
        for (const item of [this._lockItem, this._wakeItem, this._dimItem, this._pause30, this._pause60, this._resume])
            item.setSensitive(usable);
        if (!usable) {
            this.set({checked: false, subtitle: 'Service not running'});
            return;
        }

        const paused = st.pause_until > 0;
        this._syncing = true;
        this._lockItem.setToggleState(st.lock);
        this._dimItem.setToggleState(st.dim);
        this._wakeItem.setToggleState(!!st.wake);
        this._syncing = false;
        this._resume.visible = paused;
        this._pause30.visible = this._pause60.visible = st.enabled && !paused;

        let subtitle;
        if (!st.enabled) {
            subtitle = 'Off';
        } else if (paused) {
            const until = GLib.DateTime.new_from_unix_local(Math.round(st.pause_until));
            subtitle = `Paused until ${until.format('%H:%M')}`;
        } else if (st.error) {
            subtitle = 'Sensors not available';
        } else if (!st.lock && !st.dim && !st.wake) {
            subtitle = 'Nothing to do';
        } else if (st.see === false) {
            subtitle = 'Cannot see (dark or shutter)';
        } else if (st.present === false) {
            subtitle = 'Nobody seen';
        } else if (st.away) {
            subtitle = 'Looking away';
        } else {
            subtitle = st.lock ? 'Locks when you leave' : 'Watching';
        }
        this.set({checked: st.enabled && !paused, subtitle});
    }
});

const PresenceIndicator = GObject.registerClass(
class PresenceIndicator extends SystemIndicator {
    _init() {
        super._init();
        this._toggle = new PresenceToggle();
        this.quickSettingsItems.push(this._toggle);
    }

    refresh() {
        this._toggle.refresh();
    }

    destroy() {
        this.quickSettingsItems.forEach(item => item.destroy());
        super.destroy();
    }
});

export default class PresenceExtension extends Extension {
    enable() {
        this._indicator = new PresenceIndicator();
        const quickSettings = Main.panel.statusArea.quickSettings;
        quickSettings.addExternalIndicator(this._indicator);
        // The state can change behind our back (CLI, pause running out): ask again
        // whenever the quick-settings menu is opened.
        this._menu = quickSettings.menu;
        this._openId = this._menu.connect('open-state-changed', (_menu, open) => {
            if (open)
                this._indicator.refresh();
        });
    }

    disable() {
        this._menu.disconnect(this._openId);
        this._menu = null;
        this._indicator.destroy();
        this._indicator = null;
    }
}
