pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import "lib/logic.js" as Logic

// The only things the assistant can do. There is no command line here on purpose.
// Each one says what it is about to do, how careful to be, and what happened.
//   "free"    done at once
//   "outside" asks first when the chat holds text from somewhere else
//   "always"  always asks
Singleton {
    id: root

    readonly property var windows: ({ calendar: "calendarWindow", monitor: "monitorWindow", mixer: "mixerWindow", network: "networkWindow", files: "filesWindow" })
    readonly property var switches: ({
        night_light: "night light", silent: "silent mode", stay_awake: "stay awake", mute: "mute",
        microphone_mute: "microphone mute", wifi: "Wi-Fi", bluetooth: "Bluetooth"
    })

    function yes(v) { return v === true || /^(true|on|yes|1)$/i.test(String(v)); }
    function share(v) { return Math.max(0, Math.min(100, Math.round(Number(v)))); }
    function pick(list, query, name, extra) {
        let best = null;
        let top = 0;
        for (const x of list) {
            const s = Logic.score(name(x), extra ? extra(x) : "", String(query));
            if (s > top) {
                top = s;
                best = x;
            }
        }
        return best;
    }
    function app(query) {
        return pick(DesktopEntries.applications.values.filter(e => !e.noDisplay), query, e => e.name, e => e.genericName + " " + e.keywords.join(" "));
    }
    function day(text) {
        const m = String(text ?? "").match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
        if (!m)
            return null;
        const d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
        return d.getMonth() === Number(m[2]) - 1 ? d : null;
    }
    function minutes(text) {
        const m = String(text ?? "").match(/^(\d{1,2}):(\d{2})/);
        return m && Number(m[1]) < 24 && Number(m[2]) < 60 ? Number(m[1]) * 60 + Number(m[2]) : -1;
    }
    function nice(d) { return d.toLocaleDateString(Qt.locale("en_GB"), "dddd d MMMM"); }
    // Open windows of other apps, by name.
    function opened() { return Hyprland.toplevels.values.filter(w => classOf(w) !== "" && !/quickshell/i.test(classOf(w))); }
    function classOf(w) { return w.wayland?.appId || w.lastIpcObject?.class || ""; }
    function nameOf(w) {
        const id = classOf(w).toLowerCase();
        const entry = DesktopEntries.applications.values.find(e => (e.id ?? "").toLowerCase().replace(/\.desktop$/, "") === id);
        return entry?.name ?? classOf(w).split(".").pop();
    }
    // Strict on purpose: a loose match could close the wrong thing.
    function matching(a) {
        const wanted = String(a.name ?? "").toLowerCase().replace(/[^a-z0-9]/g, "");
        const here = w => !a.workspace || w.workspace?.id === Math.round(Number(a.workspace));
        if (everything(a.name))
            return opened().filter(here);
        if (/^(the )?(current|active|this|front)( (window|app|one))?$/i.test(String(a.name).trim()))
            return opened().filter(w => w === Hyprland.activeToplevel);
        if (wanted.length < 2)
            return [];
        const plain = t => t.toLowerCase().replace(/[^a-z0-9]/g, "");
        return opened().filter(w => (plain(nameOf(w)).includes(wanted) || plain(classOf(w)).includes(wanted) || (plain(nameOf(w)).length > 3 && wanted.includes(plain(nameOf(w))))) && here(w));
    }
    function everything(name) { return /^(all|everything|every app|all (apps|windows))$/i.test(String(name ?? "").trim()); }
    function ownWindow(name) {
        const n = String(name ?? "").toLowerCase().trim();
        return n === "assistant" ? "assistant" : windows[n] ?? "";
    }
    // Which screen a workspace belongs to, or "" when there is no such workspace.
    function screenOf(number) {
        for (const s of Quickshell.screens) {
            const first = Ui.firstWorkspace(s.name);
            if (number >= first && number < first + Ui.workspaceCount())
                return s.name;
        }
        return "";
    }

    readonly property var all: ({
        set_switch: {
            about: "Turn something on or off.",
            needs: { what: { type: "string", enum: Object.keys(root.switches) }, on: { type: "boolean" } },
            must: ["what", "on"],
            care: a => a.what === "bluetooth" && !root.yes(a.on) ? "always" : a.what === "wifi" || a.what === "bluetooth" ? "outside" : "free",
            says: a => "Turn " + (root.yes(a.on) ? "on " : "off ") + (root.switches[a.what] ?? a.what),
            run: a => {
                const on = root.yes(a.on);
                if (a.what === "night_light") Settings.nightLight = on;
                else if (a.what === "silent") Settings.silent = on;
                else if (a.what === "stay_awake") Tools.awake = on;
                else if (a.what === "mute") { if (Audio.soundMuted !== on) Audio.toggleSound(); }
                else if (a.what === "microphone_mute") { if (Audio.micMuted !== on) Audio.toggleMic(); }
                else if (a.what === "wifi") Net.setWifi(on);
                else if (a.what === "bluetooth" && Bluetooth.defaultAdapter) Bluetooth.defaultAdapter.enabled = on;
                else return "Error: there is no such switch";
                return "Done";
            }
        },
        set_level: {
            about: "Set the sound volume, microphone level or screen brightness, in percent.",
            needs: { what: { type: "string", enum: ["volume", "microphone", "brightness"] }, percent: { type: "number" } },
            must: ["what", "percent"],
            care: a => "free",
            says: a => "Set " + a.what + " to " + root.share(a.percent) + "%",
            run: a => {
                const v = root.share(a.percent) / 100;
                if (isNaN(v)) return "Error: percent must be a number";
                if (a.what === "volume") Audio.setSound(v);
                else if (a.what === "microphone") Audio.setMic(v);
                else if (a.what === "brightness") {
                    if (Brightness.screens.length === 0) return "Error: no screen here allows it";
                    // Never fully dark, or you could not see to undo it.
                    for (let i = 0; i < Brightness.screens.length; i++) Brightness.set(i, Math.max(0.05, v));
                }
                else return "Error: there is no such level";
                return "Done";
            }
        },
        play_sound_on: {
            about: "Send the sound to another output device, such as a headset. Leave app out to move everything.",
            needs: { device: { type: "string", description: "Name of the device" }, app: { type: "string", description: "Only this app" } },
            must: ["device"],
            care: a => "outside",
            says: a => "Play " + (a.app ? a.app : "the sound") + " on " + a.device,
            run: a => {
                const names = Audio.outputs.map(o => Audio.label(o)).join(", ");
                const device = root.pick(Audio.outputs, a.device, o => Audio.label(o), o => o.name + " " + (Audio.glyph(o) === "head" ? "headset headphones" : Audio.glyph(o) === "screen" ? "screen monitor tv" : "speakers"));
                if (!device) return "Error: no device matches. Available: " + names;
                if (!a.app) {
                    Audio.use(device);
                    return "Now playing on " + Audio.label(device);
                }
                const one = root.pick(Audio.apps, a.app, n => Audio.appLabel(n), n => n.name);
                if (!one) return "Error: that app is not playing. Playing now: " + (Audio.apps.map(n => Audio.appLabel(n)).join(", ") || "nothing");
                Audio.send(one, device);
                return Audio.appLabel(one) + " now plays on " + Audio.label(device);
            }
        },
        control_music: {
            about: "Play, pause or skip the music or video that is playing.",
            needs: { action: { type: "string", enum: ["play", "pause", "next", "previous"] } },
            must: ["action"],
            care: a => "free",
            says: a => ({ play: "Play", pause: "Pause", next: "Next track", previous: "Previous track" })[a.action] ?? "Music",
            run: a => {
                const p = Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0];
                if (!p) return "Error: nothing is playing";
                if (a.action === "next") p.next();
                else if (a.action === "previous") p.previous();
                else if (p.isPlaying !== (a.action === "play")) p.togglePlaying();
                return "Done";
            }
        },
        open_app: {
            about: "Open an installed app by name. Also opens the shell's own calendar, monitor, mixer, network and files.",
            needs: { name: { type: "string" }, workspace: { type: "number", description: "Workspace to open it on, if the user names one" } },
            must: ["name"],
            care: a => "outside",
            says: a => "Open " + a.name + (a.workspace ? " on workspace " + a.workspace : ""),
            run: a => {
                const own = root.windows[String(a.name).toLowerCase().trim()];
                const entry = own ? null : root.app(a.name);
                if (!own && !entry) return "Error: no installed app matches \"" + a.name + "\"";
                if (a.workspace) {
                    const n = Math.round(Number(a.workspace));
                    const screen = root.screenOf(n);
                    if (screen === "") return "Error: there is no workspace " + a.workspace;
                    Hypr.show(n, screen);
                }
                if (own) Ui[own] = true;
                else Tools.launch(entry);
                return "Opened " + (own ? a.name : entry.name);
            }
        },
        list_windows: {
            about: "List the open apps and which workspace each is on. Use it before closing something you are unsure about.",
            needs: {},
            must: [],
            care: a => "free",
            says: a => "Look at the open apps",
            // Names only: a window's title could be written by a web page.
            run: a => {
                const own = Object.keys(root.windows).filter(w => Ui[root.windows[w]]).map(w => w + " (part of the shell)");
                return own.concat(root.opened().map(w => root.nameOf(w) + ", workspace " + (w.workspace?.name ?? "?"))).join("\n") || "Nothing is open";
            }
        },
        close_app: {
            about: "Close an open app or window by name, such as firefox. Use current for the window in front, or all for every app. Also closes the shell's own calendar, monitor, mixer, network, files and assistant.",
            needs: { name: { type: "string" }, workspace: { type: "number", description: "Only on this workspace, if the user names one" } },
            must: ["name"],
            // Closing can lose work, so more than one window or a terminal always asks.
            care: a => {
                if (Ui[root.ownWindow(a.name)])
                    return "free";
                const found = root.matching(a);
                return found.length > 1 || found.some(w => /kitty|term|foot|alacritty|konsole|ghostty/i.test(root.classOf(w))) ? "always" : "outside";
            },
            says: a => {
                const found = Ui[root.ownWindow(a.name)] ? [] : root.matching(a);
                if (root.everything(a.name))
                    return "Close all apps" + (a.workspace ? " on workspace " + a.workspace : "") + ": " + (Array.from(new Set(found.map(w => root.nameOf(w)))).join(", ") || "none open");
                return "Close " + (found.length === 0 ? a.name : root.nameOf(found[0]) + (found.length > 1 ? " (" + found.length + " windows)" : "")) + (a.workspace ? " on workspace " + a.workspace : "");
            },
            run: a => {
                const own = root.ownWindow(a.name);
                if (Ui[own]) {
                    Ui[own] = false;
                    return "Closed";
                }
                const found = root.matching(a);
                if (found.length === 0) return "Error: no open window matches. Open now: " + (Array.from(new Set(root.opened().map(w => root.nameOf(w)))).join(", ") || "nothing");
                for (const w of found)
                    w.wayland?.close();
                return "Asked " + (root.everything(a.name) ? "all apps" : root.nameOf(found[0])) + " to close" + (found.length > 1 ? " (" + found.length + " windows)" : "") + ". An app with unsaved work may still ask the user.";
            }
        },
        show_workspace: {
            about: "Go to a workspace by number.",
            needs: { number: { type: "number" } },
            must: ["number"],
            care: a => "free",
            says: a => "Go to workspace " + a.number,
            run: a => {
                const n = Math.round(Number(a.number));
                const screen = root.screenOf(n);
                if (screen === "") return "Error: there is no workspace " + a.number;
                Hypr.show(n, screen);
                return "Done";
            }
        },
        read_calendar: {
            about: "Read the user's calendar. Use it for any question about their day, plans or free time.",
            needs: { from: { type: "string", description: "First day, as YYYY-MM-DD" }, days: { type: "number", description: "How many days, 1 to 31" } },
            must: ["from"],
            care: a => "free",
            says: a => "Look at the calendar",
            run: a => {
                const first = root.day(a.from);
                if (!first) return "Error: from must look like 2026-12-24";
                const out = [];
                for (let i = 0; i < Math.max(1, Math.min(31, Math.round(Number(a.days) || 1))); i++) {
                    const d = new Date(first.getFullYear(), first.getMonth(), first.getDate() + i);
                    const events = Agenda.on(d);
                    if (events.some(e => e.calendar !== "Mine")) Ollama.outside = true;
                    out.push(root.nice(d) + ": " + (events.map(e => e.time + " " + e.title.slice(0, 120) + (e.calendar !== "Mine" ? " (" + e.calendar + ")" : "")).join("; ") || "nothing"));
                }
                return out.join("\n");
            }
        },
        add_event: {
            about: "Add an event to the user's own calendar.",
            needs: { title: { type: "string" }, date: { type: "string", description: "YYYY-MM-DD" }, time: { type: "string", description: "Start time as HH:MM, 24 hours. Leave out for all day" } },
            must: ["title", "date"],
            care: a => "outside",
            says: a => {
                const d = root.day(a.date);
                const m = root.minutes(a.time);
                return "Add \"" + a.title + "\" on " + (d ? root.nice(d) : a.date) + (m >= 0 ? " at " + Agenda.clock(m) : "");
            },
            run: a => {
                const d = root.day(a.date);
                if (!d) return "Error: date must look like 2026-12-24";
                if (a.time && root.minutes(a.time) < 0) return "Error: time must look like 15:00";
                if (String(a.title ?? "").trim() === "") return "Error: the event needs a title";
                Agenda.add(d, String(a.title), root.minutes(a.time));
                return "Added on " + root.nice(d);
            }
        },
        computer_status: {
            about: "How the computer is doing: processor, graphics card, memory, battery, sound devices, volume and what is switched on.",
            needs: {},
            must: [],
            care: a => "free",
            says: a => "Check the computer",
            run: a => {
                const pc = v => Math.round(v * 100) + "%";
                const out = ["Processor " + pc(Stats.cpu) + (Stats.cpuTemp > 0 ? ", " + Math.round(Stats.cpuTemp) + " C" : ""),
                    "Memory " + Stats.memoryUsed.toFixed(1) + " of " + Stats.memoryTotal.toFixed(1) + " GB"];
                if (Stats.hasGpu)
                    out.push("Graphics card " + pc(Stats.gpu) + ", " + Math.round(Stats.gpuTemp) + " C, video memory " + Stats.vramUsed.toFixed(1) + " of " + Stats.vramTotal.toFixed(1) + " GB");
                if (UPower.displayDevice?.isLaptopBattery)
                    out.push("Battery " + pc(UPower.displayDevice.percentage) + (UPower.onBattery ? ", not plugged in" : ", plugged in"));
                out.push("Sound " + (Audio.soundMuted ? "muted" : pc(Audio.sound)) + " on " + Audio.label(Audio.output) + ". Devices: " + Audio.outputs.map(o => Audio.label(o)).join(", "));
                out.push("Network " + Net.kind + ". Night light " + (Settings.nightLight ? "on" : "off") + ", silent " + (Settings.silent ? "on" : "off") + ", stay awake " + (Tools.awake ? "on" : "off"));
                return out.join("\n");
            }
        },
        power: {
            about: "Lock the screen, log out, restart or shut down.",
            needs: { action: { type: "string", enum: ["lock", "logout", "restart", "shutdown"] } },
            must: ["action"],
            care: a => a.action === "lock" ? "outside" : "always",
            says: a => ({ lock: "Lock the screen", logout: "Log out, closing every app", restart: "Restart the computer", shutdown: "Shut the computer down" })[a.action] ?? "Power",
            run: a => {
                const action = ({ lock: "lock", logout: "logout", restart: "reboot", shutdown: "poweroff" })[a.action];
                if (!action) return "Error: there is no such action";
                Tools.power(action);
                return "Done";
            }
        }
    })

    // What the model is told it can call.
    readonly property var offered: Object.keys(all).map(name => ({
        type: "function",
        function: { name: name, description: all[name].about, parameters: { type: "object", properties: all[name].needs, required: all[name].must } }
    }))

    function known(name) { return Object.keys(all).includes(name); }
    function mustAsk(name, args, outside) {
        const care = all[name].care(args);
        return care === "always" || (care === "outside" && outside);
    }
    function describe(name, args) { return all[name].says(args); }
    function run(name, args) {
        try {
            return all[name].run(args);
        } catch (e) {
            console.warn("Assistant action failed:", name, e);
            return "Error: it did not work";
        }
    }
}
