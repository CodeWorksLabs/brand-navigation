/* global themePrefix */

import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { on } from "@ember/modifier";
import { action, get } from "@ember/object";
import { addObserver, removeObserver } from "@ember/object/observers";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { ajax } from "discourse/lib/ajax";
import { not, or } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import BrandNavigationIconColors from "../../components/brand-navigation-icon-colors";
import {
  isBrandNavigationTheme,
  persistThemeSettings,
  prepareThemeSettingsImport,
  snapshotPlainData,
} from "../../lib/brand-navigation-admin";
import {
  createBundle,
  MAX_BUNDLE_BYTES,
  readBundleFile,
  serializeBundle,
  validateBundle,
} from "../../lib/configuration-bundle";

const APPEARANCE_COLORS = [
  {
    setting: "bar_background_color",
    label: "bar_background",
    variable: "--tertiary",
    fallback: "#0088cc",
  },
  {
    setting: "bar_text_color",
    label: "bar_text",
    variable: "--secondary",
    fallback: "#ffffff",
  },
  {
    setting: "hover_background_color",
    label: "hover_background",
    variable: "--quaternary-low",
    fallback: "#e9e9e9",
  },
  {
    setting: "submenu_background_color",
    label: "submenu_background",
    variable: "--secondary",
    fallback: "#ffffff",
  },
  {
    setting: "submenu_text_color",
    label: "submenu_text",
    variable: "--primary",
    fallback: "#222222",
  },
  {
    setting: "submenu_hover_text_color",
    label: "submenu_hover_text",
    variable: "--primary",
    inheritsFrom: "submenu_text_color",
    fallback: "#222222",
  },
  {
    setting: "header_icon_color",
    label: "header_icon",
    variable: "--d-header-icon-color",
    fallback: "#919191",
  },
  {
    setting: "header_icon_hover_color",
    label: "header_icon_hover",
    variable: "--d-header-icon-color--hover",
    fallback: "#222222",
  },
  {
    setting: "header_text_color",
    label: "header_text",
    variable: "--header_primary",
    fallback: "#222222",
  },
  {
    setting: "header_text_hover_color",
    label: "header_text_hover",
    variable: "--header_primary",
    fallback: "#222222",
  },
  {
    setting: "header_hover_background_color",
    label: "header_hover_background",
    variable: "--primary-low",
    fallback: "#e9e9e9",
  },
];

function normalizedHexColor(value) {
  const hex = value?.trim();

  if (/^#[0-9a-f]{6}$/i.test(hex)) {
    return hex.toUpperCase();
  }

  if (/^[0-9a-f]{6}$/i.test(hex)) {
    return `#${hex.toUpperCase()}`;
  }

  if (/^#[0-9a-f]{3}$/i.test(hex)) {
    return `#${[...hex.slice(1)].map((character) => character.repeat(2)).join("")}`;
  }

  const rgb = hex?.match(
    /^rgba?\(\s*(\d+)\s*[, ]\s*(\d+)\s*[, ]\s*(\d+)(?:\s*[,/]\s*[\d.]+)?\s*\)$/i
  );

  if (!rgb) {
    return undefined;
  }

  const channels = rgb.slice(1, 4).map(Number);
  if (channels.some((channel) => channel > 255)) {
    return undefined;
  }

  return `#${channels
    .map((channel) => channel.toString(16).padStart(2, "0"))
    .join("")}`;
}

export default class BrandNavigationBundles extends Component {
  @tracked bundle;
  @tracked bundleText = "";
  @tracked errors = [];
  @tracked fileName;
  @tracked readingBundle = false;
  @tracked saving = false;
  @tracked success;
  @tracked appearanceValues = {};
  @tracked nativeColorSettings = [];
  @tracked observedTheme;

  bundleSelection = 0;

  willDestroy() {
    this.bundleSelection++;
    this.stopObservingNativeColors();
    super.willDestroy();
  }

  stopObservingNativeColors() {
    for (const setting of this.nativeColorSettings) {
      removeObserver(setting, "value", this, this.nativeColorChanged);
    }
  }

  @action
  observeNativeColors() {
    const settings = this.theme.settings.filter((setting) =>
      APPEARANCE_COLORS.some((color) => color.setting === setting.setting)
    );
    if (
      this.observedTheme === this.theme &&
      settings.length === this.nativeColorSettings.length &&
      settings.every(
        (setting, index) => setting === this.nativeColorSettings[index]
      )
    ) {
      return;
    }

    this.stopObservingNativeColors();
    this.observedTheme = this.theme;
    this.nativeColorSettings = settings;
    for (const setting of settings) {
      // Native ThemeSettings remains Ember-observable; cleanup is paired in
      // stopObservingNativeColors rather than retaining a global observer.
      // eslint-disable-next-line ember/no-observers
      addObserver(setting, "value", this, this.nativeColorChanged);
    }
  }

  @action
  nativeColorChanged() {
    // Native theme settings use Ember's observable value, not @tracked. Bridge
    // its save notifications into this panel's tracked rendering dependencies.
    this.nativeColorSettings = [...this.nativeColorSettings];
  }

  get appearanceSettings() {
    return this.observedTheme === this.theme
      ? this.nativeColorSettings
      : this.theme.settings;
  }

  get currentAppearanceValues() {
    // Only locally edited colors are drafts. Untouched colors follow native
    // setting saves instead of retaining a snapshot from component creation.
    return Object.fromEntries(
      this.appearanceColorDefinitions.map(({ setting }) => [
        setting,
        Object.hasOwn(this.appearanceValues, setting)
          ? this.appearanceValues[setting]
          : normalizedHexColor(
              get(
                this.appearanceSettings.find(
                  (candidate) => candidate.setting === setting
                ),
                "value"
              )
            ) || "",
      ])
    );
  }

  get theme() {
    return this.args.outletArgs.theme;
  }

  get isBrandNavigation() {
    return isBrandNavigationTheme(this.theme);
  }

  get importDisabled() {
    return (
      !this.bundle ||
      this.errors.length > 0 ||
      this.readingBundle ||
      this.saving
    );
  }

  get appearanceColorDefinitions() {
    const settingNames = new Set(
      this.theme.settings.map((setting) => setting.setting)
    );
    return APPEARANCE_COLORS.filter((color) => settingNames.has(color.setting));
  }

  get appearanceColors() {
    const values = this.currentAppearanceValues;
    return this.appearanceColorDefinitions.map((color) => ({
      ...color,
      enabled: Boolean(values[color.setting]),
      value:
        normalizedHexColor(values[color.setting]) || this.inheritedColor(color),
    }));
  }

  get appearanceDirty() {
    const values = this.currentAppearanceValues;
    return this.appearanceColorDefinitions.some(({ setting }) => {
      const persisted =
        normalizedHexColor(
          get(
            this.appearanceSettings.find(
              (candidate) => candidate.setting === setting
            ),
            "value"
          )
        ) || "";
      return persisted !== values[setting];
    });
  }

  inheritedColor(color) {
    const configuredParent = normalizedHexColor(
      this.currentAppearanceValues[color.inheritsFrom]
    );
    if (configuredParent) {
      return configuredParent;
    }

    const siteColor = getComputedStyle(document.documentElement)
      .getPropertyValue(color.variable)
      .trim();

    return normalizedHexColor(siteColor) || color.fallback;
  }

  currentSettings() {
    return Object.fromEntries(
      this.theme.settings.map((setting) => [setting.setting, setting.value])
    );
  }

  persistSettings(settings) {
    const theme = this.theme;
    return persistThemeSettings(theme.id, settings, async (url, options) => {
      const response = await ajax(url, options);
      const savedSettings = response?.theme?.settings ?? response?.settings;

      if (Array.isArray(savedSettings)) {
        // A native save can leave the page's accepted values stale. Reconcile
        // saved colors from the response, not from the pre-save page snapshot.
        for (const { setting, value } of savedSettings) {
          if (APPEARANCE_COLORS.some((color) => color.setting === setting)) {
            theme.settings
              .find((candidate) => candidate.setting === setting)
              ?.set("value", value);
          }
        }
      }

      return response;
    });
  }

  readBundle(file) {
    return readBundleFile(file);
  }

  loadBundleText(text, fileName) {
    this.bundle = undefined;
    this.bundleText = text;
    this.errors = [];
    this.fileName = fileName;
    this.success = undefined;

    if (!text.trim()) {
      return;
    }

    if (new TextEncoder().encode(text).length > MAX_BUNDLE_BYTES) {
      this.errors = [
        i18n(themePrefix("brand_navigation.bundles.file_too_large"), {
          count: MAX_BUNDLE_BYTES.toLocaleString(),
        }),
      ];
      return;
    }

    try {
      const bundle = JSON.parse(text);
      this.errors = validateBundle(bundle);
      this.bundle = this.errors.length ? undefined : bundle;
    } catch (error) {
      this.errors = [error.message];
    }
  }

  @action
  async selectBundle(event) {
    const [file] = event.target.files;

    if (!file) {
      return;
    }

    const selection = ++this.bundleSelection;
    this.bundle = undefined;
    this.bundleText = "";
    this.errors = [];
    this.fileName = file.name;
    this.readingBundle = true;
    this.success = undefined;

    try {
      const text = await this.readBundle(file);

      if (selection === this.bundleSelection) {
        this.loadBundleText(text, file.name);
      }
    } catch (error) {
      if (selection === this.bundleSelection) {
        this.errors = [error.message];
      }
    } finally {
      if (selection === this.bundleSelection) {
        this.readingBundle = false;
      }
    }
  }

  @action
  updateBundleText(event) {
    this.bundleSelection++;
    this.readingBundle = false;
    this.loadBundleText(event.target.value);
  }

  @action
  updateAppearanceColor(event) {
    const { setting } = event.target.dataset;
    this.appearanceValues = {
      ...this.appearanceValues,
      [setting]: event.target.value.toUpperCase(),
    };
    this.success = undefined;
  }

  @action
  toggleAppearanceColor(event) {
    const { setting } = event.target.dataset;
    const color = this.appearanceColorDefinitions.find(
      (candidate) => candidate.setting === setting
    );
    this.appearanceValues = {
      ...this.appearanceValues,
      [setting]: event.target.checked ? this.inheritedColor(color) : "",
    };
    this.success = undefined;
  }

  @action
  setIconColorSaving(value) {
    if (!this.isDestroying && !this.isDestroyed) {
      this.saving = value;
    }
  }

  @action
  async saveAppearance() {
    if (!this.appearanceDirty || this.saving) {
      return;
    }

    // Submit only explicit edits. Untouched values may be stale after a native
    // save and must never be sent back merely because another color changed.
    // Inherit all intentionally puts every defined color in appearanceValues.
    const submittedAppearance = snapshotPlainData(
      Object.fromEntries(
        this.appearanceColorDefinitions
          .filter(({ setting }) =>
            Object.hasOwn(this.appearanceValues, setting)
          )
          .map(({ setting }) => [setting, this.appearanceValues[setting]])
      )
    );

    this.saving = true;
    this.errors = [];
    this.success = undefined;

    try {
      await this.persistSettings(submittedAppearance);

      for (const [name, value] of Object.entries(submittedAppearance)) {
        this.theme.settings
          .find((setting) => setting.setting === name)
          ?.set("value", value);
      }

      this.appearanceValues = {};

      this.success = i18n(
        themePrefix("brand_navigation.appearance.save_success")
      );
    } catch (error) {
      const responseErrors = error.jqXHR?.responseJSON?.errors;
      this.errors = [
        (Array.isArray(responseErrors)
          ? responseErrors.join(" ")
          : responseErrors) ||
          error.message ||
          i18n(themePrefix("brand_navigation.appearance.save_error")),
      ];
    } finally {
      this.saving = false;
    }
  }

  @action
  async resetAppearance() {
    this.appearanceValues = Object.fromEntries(
      this.appearanceColorDefinitions.map(({ setting }) => [setting, ""])
    );
    if (!this.appearanceDirty) {
      // A no-op reset must not mask subsequent saves in the native editor.
      this.appearanceValues = {};
      return;
    }
    await this.saveAppearance();
  }

  @action
  async importBundle() {
    if (this.importDisabled) {
      return;
    }

    const submittedBundle = snapshotPlainData(this.bundle);

    this.saving = true;
    this.errors = [];
    this.success = undefined;

    try {
      const persistedSettings = prepareThemeSettingsImport(
        this.theme,
        submittedBundle
      );

      const submittedSettings = await this.persistSettings(persistedSettings);

      for (const [name, value] of Object.entries(submittedSettings)) {
        this.theme.settings
          .find((setting) => setting.setting === name)
          .set(
            "value",
            name === "navigation_items" ? JSON.parse(value) : value
          );
      }

      this.appearanceValues = Object.fromEntries(
        Object.entries(this.appearanceValues).filter(
          ([setting]) => !Object.hasOwn(submittedSettings, setting)
        )
      );

      this.success = i18n(
        themePrefix("brand_navigation.bundles.import_success")
      );
    } catch (error) {
      const responseErrors = error.jqXHR?.responseJSON?.errors;

      this.errors = [
        (Array.isArray(responseErrors)
          ? responseErrors.join(" ")
          : responseErrors) ||
          error.message ||
          i18n(themePrefix("brand_navigation.bundles.import_error")),
      ];
    } finally {
      this.saving = false;
    }
  }

  @action
  exportBundle() {
    let bundle;

    try {
      bundle = createBundle(this.currentSettings(), {
        exported_at: new Date().toISOString(),
        source_theme_id: this.theme.id,
        source_theme_name: this.theme.name,
      });
    } catch (error) {
      this.success = undefined;
      this.errors = [error.message];
      return;
    }

    this.errors = [];
    const blob = new Blob([serializeBundle(bundle)], {
      type: "application/json",
    });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");

    anchor.href = url;
    anchor.download = "brand-navigation-settings.json";
    anchor.click();
    URL.revokeObjectURL(url);
  }

  <template>
    {{#if this.isBrandNavigation}}
      <section
        id="brand-navigation-appearance"
        class="brand-navigation-admin-panel control-unit"
        {{didInsert this.observeNativeColors}}
        {{didUpdate this.observeNativeColors this.theme this.theme.settings}}
      >
        <div class="mini-title">
          {{i18n (themePrefix "brand_navigation.appearance.title")}}
        </div>
        <p class="description">
          {{i18n (themePrefix "brand_navigation.appearance.description")}}
        </p>
        <p class="description brand-navigation-admin-panel__scope">
          {{i18n (themePrefix "brand_navigation.appearance.scope")}}
        </p>

        <div class="brand-navigation-admin-panel__color-grid">
          {{#each this.appearanceColors key="setting" as |color|}}
            <div class="brand-navigation-admin-panel__color">
              <input
                type="color"
                value={{color.value}}
                disabled={{or this.saving (not color.enabled)}}
                data-setting={{color.setting}}
                aria-label={{i18n
                  (themePrefix
                    (concat "brand_navigation.appearance." color.label)
                  )
                }}
                {{on "input" this.updateAppearanceColor}}
              />
              <span class="brand-navigation-admin-panel__color-copy">
                <span class="brand-navigation-admin-panel__color-name">
                  {{i18n
                    (themePrefix
                      (concat "brand_navigation.appearance." color.label)
                    )
                  }}
                </span>
                <label>
                  <input
                    type="checkbox"
                    checked={{color.enabled}}
                    disabled={{this.saving}}
                    data-setting={{color.setting}}
                    aria-label={{i18n
                      (themePrefix "brand_navigation.appearance.custom_for")
                      setting=(i18n
                        (themePrefix
                          (concat "brand_navigation.appearance." color.label)
                        )
                      )
                    }}
                    {{on "change" this.toggleAppearanceColor}}
                  />
                  {{i18n (themePrefix "brand_navigation.appearance.custom")}}
                </label>
                {{#unless color.enabled}}
                  <span class="brand-navigation-admin-panel__inherit">
                    {{i18n
                      (themePrefix "brand_navigation.appearance.inherited")
                      variable=color.variable
                    }}
                  </span>
                {{/unless}}
              </span>
            </div>
          {{/each}}
        </div>

        <div class="brand-navigation-admin-panel__appearance-controls">
          <DButton
            @action={{this.saveAppearance}}
            @disabled={{not this.appearanceDirty}}
            @isLoading={{this.saving}}
            @icon="check"
            @translatedLabel={{i18n
              (themePrefix "brand_navigation.appearance.save")
            }}
            class="btn-primary"
          />
          <DButton
            @action={{this.resetAppearance}}
            @disabled={{this.saving}}
            @icon="arrow-rotate-left"
            @translatedLabel={{i18n
              (themePrefix "brand_navigation.appearance.reset")
            }}
            class="btn-default"
          />
        </div>
        <BrandNavigationIconColors
          @theme={{this.theme}}
          @disabled={{this.saving}}
          @onSavingChange={{this.setIconColorSaving}}
        />
      </section>

      <section class="brand-navigation-bundles control-unit">
        <div class="mini-title">
          {{i18n (themePrefix "brand_navigation.bundles.title")}}
        </div>
        <p class="description">
          {{i18n (themePrefix "brand_navigation.bundles.description")}}
        </p>
        <div class="brand-navigation-bundles__controls">
          <label class="btn btn-default">
            {{i18n (themePrefix "brand_navigation.bundles.choose")}}
            <input
              type="file"
              accept="application/json,.json"
              disabled={{this.saving}}
              {{on "change" this.selectBundle}}
            />
          </label>
          <DButton
            @action={{this.importBundle}}
            @disabled={{this.importDisabled}}
            @isLoading={{this.readingBundle}}
            @icon="upload"
            @translatedLabel={{i18n
              (themePrefix "brand_navigation.bundles.import")
            }}
            class="btn-primary"
          />
          <DButton
            @action={{this.exportBundle}}
            @disabled={{this.saving}}
            @icon="download"
            @translatedLabel={{i18n
              (themePrefix "brand_navigation.bundles.export")
            }}
            class="btn-default"
          />
        </div>

        <label class="brand-navigation-bundles__paste-label">
          {{i18n (themePrefix "brand_navigation.bundles.paste")}}
          <textarea
            value={{this.bundleText}}
            disabled={{this.saving}}
            placeholder={{i18n
              (themePrefix "brand_navigation.bundles.paste_placeholder")
            }}
            {{on "input" this.updateBundleText}}
          ></textarea>
        </label>

        {{#if this.fileName}}
          <p>{{this.fileName}}</p>
        {{/if}}
        {{#each this.errors as |error|}}
          <div class="alert alert-error" role="alert">{{error}}</div>
        {{/each}}
        {{#if this.success}}
          <div class="alert alert-success" role="status" aria-live="polite">
            {{this.success}}
          </div>
        {{/if}}
      </section>
    {{/if}}
  </template>
}
