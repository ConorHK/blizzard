// Applied at every start.
pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
pref("general.autoScroll", true);
pref("browser.ctrlTab.sortByRecentlyUsed", true);
pref("browser.fullscreen.autohide", false);
pref("browser.nova.enabled", false);
pref("browser.tabs.closeWindowWithLastTab", true);
// Old sidebar has no launcher; userChrome hides its header.
pref("sidebar.revamp", false);

// textfox needs these.
pref("svg.context-properties.content.enabled", true);
pref("layout.css.has-selector.enabled", true);

// The theme fonts, with sizes in px.
pref("font.name.monospace.x-western", "{{font-monospace}}");
pref("font.name.sans-serif.x-western", "{{font-sans-serif}}");
pref("font.name.serif.x-western", "{{font-serif}}");
pref("font.size.monospace.x-western", {{font-size-terminal-px}});
pref("font.size.variable.x-western", {{font-size-applications-px}});
