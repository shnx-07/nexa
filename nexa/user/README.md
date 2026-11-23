# NEXA Safe User-Override Layer

This directory (`~/.config/nexa/user/`) is your safe, persistent override zone.
Files placed here are **never** modified or overwritten by upstream NEXA updates or Git pulls.

## Supported Override Files

1. **`user_theme.json`**:
   Override specific Material 3 colors or semantic roles without modifying Matugen templates.
   Example:
   ```json
   {
     "colors": {
       "primary": "#ffd043",
       "secondary": "#ff9800",
       "surface": "#121415"
     }
   }
   ```

2. **`user_settings.json`**:
   Override persistent runtime flags and state overrides.

3. **`user_binds.conf`**:
   Custom user compositor or application shortcuts.
