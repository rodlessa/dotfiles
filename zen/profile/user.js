// matugen/Zen: allow chrome/userChrome.css to load.
// Firefox/Zen only reads userChrome.css when this pref is true; user.js is
// re-applied at every startup, so this survives Zen rewriting prefs.js.
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
