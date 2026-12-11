(function () {
    "use strict";

    // The site sets no cookies and loads nothing from other sites. The only thing
    // it stores is the theme choice, in this browser's local storage.
    var THEME_KEY = "nitsy_theme";

    function readPreference(key) {
        try {
            return localStorage.getItem(key);
        } catch (error) {
            return null;
        }
    }

    function writePreference(key, value) {
        try {
            localStorage.setItem(key, value);
        } catch (error) {
            // The current page still honours the choice when storage is unavailable.
        }
    }

    // Three-way toggle (light / dark / system) in the header. The <html> element
    // already carries data-theme from the inline <script> in <head>, so there is
    // no flash; this wires the controls and keeps the stored choice.
    function setupTheme() {
        var html = document.documentElement;
        var controls = Array.prototype.slice.call(document.querySelectorAll('.theme-toggle-group input[name="theme"]'));
        var allowedThemes = ["light", "dark", "system"];

        function applyTheme(theme, moveFocus) {
            if (allowedThemes.indexOf(theme) === -1) theme = "system";
            html.setAttribute("data-theme", theme);
            writePreference(THEME_KEY, theme);

            controls.forEach(function (control) {
                var selected = control.dataset.themeValue === theme;
                control.checked = selected;
                control.closest(".theme-option").classList.toggle("active", selected);
                if (selected && moveFocus) control.focus();
            });
        }

        controls.forEach(function (control) {
            control.addEventListener("change", function () {
                if (control.checked) applyTheme(control.dataset.themeValue, false);
            });
        });

        applyTheme(readPreference(THEME_KEY) || "system", false);
    }

    function setFooterYear() {
        var year = document.getElementById("year");
        if (year) year.textContent = new Date().getFullYear();
    }

    setupTheme();
    setFooterYear();
})();
