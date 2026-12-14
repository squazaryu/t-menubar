#!/bin/bash
set -euo pipefail
umask 077

readonly app=/Applications/T-MenuBar.app
readonly bundle_id=local.tumowuh.TMenuBar
readonly tap=squazaryu/tap
readonly cask="$tap/t-menubar"
readonly support="$HOME/Library/Application Support/T-MenuBar"
readonly request_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
readonly request="$request_dir/request.json"
readonly lock="$support/homebrew-update.lock"

fail() { printf '%s\n' "$*" >&2; exit 1; }
value() { /usr/bin/plutil -extract "$1" raw -o - "$2"; }

matches_app() {
    local directory="$1" info="$1/Contents/Info.plist"
    local version="$2" build="$3"
    [[ -d "$directory" && ! -L "$directory" ]] &&
        [[ "$(value CFBundleIdentifier "$info")" == "$bundle_id" ]] &&
        [[ "$(value CFBundleShortVersionString "$info")" == "$version" ]] &&
        [[ "$(value CFBundleVersion "$info")" == "$build" ]] &&
        /usr/bin/codesign --verify --deep --strict "$directory"
}

running_app() {
    /usr/bin/osascript -l JavaScript - "$app" "$bundle_id" "$1" <<'JXA'
function run([expectedPath, identifier, action]) {
    ObjC.import("AppKit");
    const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(identifier);
    let found = false;
    for (let i = 0; i < apps.count; i++) {
        const app = apps.objectAtIndex(i);
        if (ObjC.unwrap(app.bundleURL.path) !== expectedPath || app.terminated) continue;
        found = true;
        if (action === "quit" && !app.terminate) throw new Error("Не удалось завершить T‑MenuBar.");
    }
    return found ? "running" : "closed";
}
JXA
}

[[ -f "$request" && ! -L "$request" ]] || fail "Начните обновление в настройках T‑MenuBar."
[[ "${request_dir##*/}" == T-MenuBar-Update-* ]] || fail "Некорректный каталог обновления."
[[ "$(/usr/bin/stat -f '%u:%Lp' "$request_dir")" == "$(/usr/bin/id -u):700" ]] || fail "Некорректные права запроса."

old_version=$(value installedVersion "$request")
old_build=$(value installedBuild "$request")
version=$(value release.version "$request")
build=$(value release.build "$request")
sha=$(value release.sha256 "$request")
restore_group=$(value restoreCollapsedGroup "$request")
version_pattern='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
[[ "$old_version" =~ $version_pattern && "$version" =~ $version_pattern &&
   "$old_build" =~ ^[1-9][0-9]*$ && "$build" =~ ^[1-9][0-9]*$ && "$sha" =~ ^[0-9a-f]{64}$ &&
   ( "$restore_group" == true || "$restore_group" == false ) ]] || fail "Некорректные данные запроса."
[[ "$version.$build" != "$old_version.$old_build" &&
   "$(printf '%s\n' "$version.$build" "$old_version.$old_build" | /usr/bin/sort -V | /usr/bin/tail -n 1)" == "$version.$build" ]] ||
    fail "Ожидаемая сборка должна быть новее установленной."

if [[ -x /opt/homebrew/bin/brew ]]; then brew=/opt/homebrew/bin/brew
elif [[ -x /usr/local/bin/brew ]]; then brew=/usr/local/bin/brew
else fail "Homebrew не найден. Установите его через https://brew.sh и повторите попытку."
fi

mkdir -p "$support"
mkdir "$lock" 2>/dev/null || fail "Обновление уже выполняется. Если Терминал был закрыт принудительно, проверьте $lock."
reopen=false
backup=""
finish() {
    local result=$?
    trap - EXIT
    if (( result != 0 )) && [[ -n "$backup" && -d "$backup/T-MenuBar.app" ]] &&
       ! matches_app "$app" "$old_version" "$old_build"; then
        if [[ -e "$app" || -L "$app" ]]; then
            mv "$app" "$backup/failed-T-MenuBar.app" || reopen=false
        fi
        if [[ ! -e "$app" && ! -L "$app" ]]; then
            /usr/bin/ditto "$backup/T-MenuBar.app" "$app" || reopen=false
        fi
    fi
    if [[ "$reopen" == true && -d "$app" ]]; then
        if [[ "$restore_group" == true ]]; then
            /usr/bin/open "$app" --args --restore-collapsed-group || true
        else
            /usr/bin/open "$app" || true
        fi
    fi
    rmdir "$lock" 2>/dev/null || true
    rm -f -- "$request" "$request_dir/UpdateWithHomebrew.command"
    rmdir "$request_dir" 2>/dev/null || true
    if (( result != 0 )); then
        echo "Обновление завершилось с ошибкой. Подробности приведены выше." >&2
        if [[ -n "$backup" ]]; then echo "Резервная копия: $backup" >&2; fi
    fi
    exit "$result"
}
trap finish EXIT

matches_app "$app" "$old_version" "$old_build" || fail "Установленная версия изменилась. Снова проверьте обновления."
export HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1 HOMEBREW_NO_ANALYTICS=1
"$brew" update
export HOMEBREW_NO_AUTO_UPDATE=1
if ! "$brew" tap | /usr/bin/grep -Fx "$tap" >/dev/null; then "$brew" tap "$tap"; fi
if "$brew" command trust >/dev/null 2>&1; then "$brew" trust --cask "$cask"; fi

metadata=$("$brew" info --cask --json=v2 "$cask")
cask_value() { printf '%s\n' "$metadata" | value "casks.0.$1" -; }
[[ "$(cask_value full_token)" == "$cask" && "$(cask_value version)" == "$version,$build" &&
   "$(cask_value sha256)" == "$sha" ]] || fail "Пакет в Homebrew не совпадает с выпуском. Снова проверьте обновления."
"$brew" fetch --cask "$cask"
asset=$("$brew" --cache --cask "$cask")
asset_checksum=$(/usr/bin/shasum -a 256 -- "$asset")
[[ "${asset_checksum%% *}" == "$sha" ]] || fail "SHA‑256 загруженного образа не совпадает с манифестом."

matches_app "$app" "$old_version" "$old_build" || fail "Установленная версия изменилась во время проверки."
if [[ "$(running_app status)" == running ]]; then
    running_app quit >/dev/null
    for (( attempt=0; attempt<50; attempt++ )); do
        if [[ "$(running_app status)" == closed ]]; then break; fi
        sleep 0.2
    done
    [[ "$(running_app status)" == closed ]] || fail "T‑MenuBar ещё открыт. Завершите его и запустите обновление снова."
    reopen=true
fi

mkdir -p "$support/Backups"
backup=$(mktemp -d "$support/Backups/before-homebrew-XXXXXXXX")
if "$brew" list --cask "$cask" >/dev/null 2>&1; then
    /usr/bin/ditto "$app" "$backup/T-MenuBar.app"
    matches_app "$backup/T-MenuBar.app" "$old_version" "$old_build"
    if [[ "$(cask_value installed)" == "$version,$build" ]]; then
        "$brew" reinstall --cask --no-ask --require-sha --appdir=/Applications "$cask"
    else
        "$brew" upgrade --cask --no-ask --no-quit --require-sha --appdir=/Applications "$cask"
    fi
else
    mv "$app" "$backup/T-MenuBar.app"
    "$brew" install --cask --no-ask --require-sha --appdir=/Applications "$cask"
fi
matches_app "$app" "$version" "$build" || fail "Не удалось проверить установленную копию."
printf 'Установлена версия %s (%s). Резервная копия: %s\n' "$version" "$build" "$backup"
