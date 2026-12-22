"""Enable or restore the genuine signup rehearsal on the dedicated local stack.

This changes only the tracked local config file. It never runs Docker, SQL,
a remote CLI command, or a database reset. Stop/start the local stack after
each change. Do not commit the temporary enabled config.
"""
import argparse
from pathlib import Path
import tomllib

MARKER = "\n# M41 temporary local signup acceptance; restore after testing.\n"
BLOCK = MARKER + "[auth.email]\nenable_signup = true\nenable_confirmations = true\n\n[local_smtp]\nenabled = true\nport = 54324\n"
OFF = "enable_signup = false"
ON = "enable_signup = true"
OLD_URL = 'site_url = "http://localhost:3000"'
TEST_URL = 'site_url = "http://127.0.0.1:3003"'


def validate(text, enabled):
    cfg = tomllib.loads(text)
    if (cfg.get("project_id") != "almaskan_erp_local"
            or cfg.get("api", {}).get("port") != 54321
            or cfg.get("db", {}).get("port") != 54322
            or cfg.get("auth", {}).get("enable_signup") is not enabled
            or cfg.get("auth", {}).get("site_url") != (
                "http://127.0.0.1:3003" if enabled else "http://localhost:3000")):
        raise ValueError("Unexpected local stack config")
    if enabled:
        if (cfg["auth"].get("email") != {"enable_signup": True, "enable_confirmations": True}
                or cfg.get("local_smtp") != {"enabled": True, "port": 54324}):
            raise ValueError("Unexpected confirmation config")
    elif "email" in cfg["auth"] or "local_smtp" in cfg:
        raise ValueError("Existing email configuration must be reviewed manually")


def transform(original, action):
    if action == "enable":
        if original.endswith(BLOCK):
            validate(original, True)
            return original
        validate(original, False)
        if original.count(OFF) != 1 or original.count(OLD_URL) != 1 or MARKER in original:
            raise ValueError("Unexpected local configuration")
        result = original.replace(OFF, ON, 1).replace(OLD_URL, TEST_URL, 1) + BLOCK
        validate(result, True)
        return result
    if action == "restore":
        if not original.endswith(BLOCK):
            validate(original, False)
            return original
        validate(original, True)
        base = original[:-len(BLOCK)]
        if base.count(ON) != 1 or base.count(TEST_URL) != 1:
            raise ValueError("Unexpected temporary configuration")
        result = base.replace(ON, OFF, 1).replace(TEST_URL, OLD_URL, 1)
        validate(result, False)
        return result
    raise ValueError("Unknown action")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("enable", "restore"))
    args = parser.parse_args()
    path = Path(__file__).resolve().parent.parent / "supabase" / "config.toml"
    if path.is_symlink() or not path.is_file():
        raise SystemExit("Refused: expected tracked local config")
    try:
        with path.open("r", encoding="utf-8", newline="") as handle:
            raw = handle.read()
        # Preserve the checkout's original line endings exactly.
        crlf = "\r\n" in raw
        if crlf and "\n" in raw.replace("\r\n", ""):
            raise ValueError("Mixed newline style")
        text = raw.replace("\r\n", "\n")
        result = transform(text, args.action)
        if result != text:
            with path.open("w", encoding="utf-8", newline="") as handle:
                handle.write(result.replace("\n", "\r\n") if crlf else result)
        print("LOCAL_SIGNUP_CONFIG_" + ("ENABLED" if args.action == "enable" else "RESTORED"))
        print("Restart only the local Supabase stack; no database reset or remote push.")
    except (OSError, ValueError):
        raise SystemExit("Local signup configuration refused; inspect supabase/config.toml before continuing.")


if __name__ == "__main__":
    main()
