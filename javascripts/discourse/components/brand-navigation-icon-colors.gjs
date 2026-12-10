/* global themePrefix */

import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action, get } from "@ember/object";
import { addObserver, removeObserver } from "@ember/object/observers";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { ajax } from "discourse/lib/ajax";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import {
  persistThemeSettings,
  prepareThemeSettingsImport,
  snapshotPlainData,
  supportsIconColors,
} from "../lib/brand-navigation-admin";
import { createBundle } from "../lib/configuration-bundle";
import {
  normalizeIconColor,
  preserveLegacyIconColors,
  socialIconColor,
} from "../lib/icon-colors";

export default class BrandNavigationIconColors extends Component {
  @tracked drafts = {};
  @tracked revision = 0;
  @tracked saving = false;
  @tracked error;
  @tracked success;

  originalNavigation;
  observedSetting;

  willDestroy() {
    this.stopObserving();
    super.willDestroy();
  }

  get nativeSetting() {
    return this.args.theme.settings.find(
      (setting) => setting.setting === "navigation_items"
    );
  }

  get supported() {
    return supportsIconColors(this.nativeSetting);
  }

  @action
  observeNavigation() {
    if (this.observedSetting === this.nativeSetting) {
      return;
    }
    this.stopObserving();
    this.observedSetting = this.nativeSetting;
    if (this.observedSetting) {
      // Native setting changes must invalidate the picker rows too.
      // eslint-disable-next-line ember/no-observers
      addObserver(this.observedSetting, "value", this, this.navigationChanged);
    }
    this.revision++;
  }

  stopObserving() {
    if (this.observedSetting) {
      removeObserver(
        this.observedSetting,
        "value",
        this,
        this.navigationChanged
      );
    }
  }

  @action
  navigationChanged() {
    this.revision++;
  }

  get navigationItems() {
    this.revision;
    const value = get(this.nativeSetting, "value");
    const items =
      typeof value === "string"
        ? JSON.parse(value)
        : snapshotPlainData(value || []);
    return Array.isArray(items) ? items : [];
  }

  get busy() {
    return !this.supported || this.saving || this.args.disabled;
  }

  get saveDisabled() {
    return this.busy || !Object.keys(this.drafts).length;
  }

  get rows() {
    const rows = [];
    this.navigationItems.forEach((item, index) => {
      rows.push({
        item,
        key: String(index),
        position: String(index + 1),
        surface: item.surface || "bar",
      });
      (item.children || []).forEach((child, childIndex) => {
        rows.push({
          item: child,
          key: `${index}:${childIndex}`,
          position: `${index + 1}.${childIndex + 1}`,
          surface: "bar",
        });
      });
    });
    return rows
      .filter(({ item }) => item.icon)
      .map(({ item, key, position, surface }) => {
        const label = i18n(themePrefix("brand_navigation.icon_colors.item"), {
          position,
          label: item.label,
        });
        const values = { ...item, ...this.drafts[key] };
        return {
          key,
          label,
          surface: i18n(
            themePrefix(
              `brand_navigation.icon_colors.${surface === "site_header" ? "header" : "bar"}`
            )
          ),
          states: ["normal", "hover"].map((state) => {
            const prefix =
              state === "hover" ? "icon_hover_color" : "icon_color";
            const mode = values[`${prefix}_mode`] || "theme";
            const title = i18n(
              themePrefix(`brand_navigation.icon_colors.${state}`)
            );
            const fieldLabel = `${label} — ${title}`;
            return {
              key: state,
              prefix,
              title,
              sourceLabel: i18n(
                themePrefix("brand_navigation.icon_colors.source_for"),
                { label: fieldLabel }
              ),
              hexLabel: i18n(
                themePrefix("brand_navigation.icon_colors.hex_for"),
                { label: fieldLabel }
              ),
              pickerLabel: i18n(
                themePrefix("brand_navigation.icon_colors.picker_for"),
                { label: fieldLabel }
              ),
              custom: mode === "custom",
              value: values[prefix] || "",
              pickerValue:
                normalizeIconColor(values[prefix]) ||
                socialIconColor(item.icon) ||
                "#000000",
              brandValue:
                mode === "brand" ? socialIconColor(item.icon) : undefined,
              options: ["theme", "brand", "custom"].map((value) => ({
                value,
                selected: value === mode,
                label: i18n(
                  themePrefix(`brand_navigation.icon_colors.${value}`)
                ),
              })),
            };
          }),
        };
      });
  }

  @action
  change(event) {
    if (this.busy) {
      return;
    }
    const { key, prefix, field } = event.target.dataset;
    const [index, childIndex] = key.split(":").map(Number);
    const item =
      childIndex === undefined
        ? this.navigationItems[index]
        : this.navigationItems[index].children[childIndex];
    this.originalNavigation ??= JSON.stringify(this.navigationItems);
    const draft = { ...this.drafts[key] };
    if (field === "mode") {
      draft[`${prefix}_mode`] = event.target.value;
      if (
        event.target.value === "custom" &&
        !normalizeIconColor(draft[prefix] ?? item[prefix])
      ) {
        draft[prefix] = socialIconColor(item.icon) || "#000000";
      }
    } else {
      draft[prefix] = event.target.value.toUpperCase();
    }
    this.drafts = { ...this.drafts, [key]: draft };
    this.error = undefined;
    this.success = undefined;
  }

  @action
  cancel() {
    if (!this.busy) {
      this.drafts = {};
      this.originalNavigation = undefined;
      this.error = undefined;
      this.success = undefined;
    }
  }

  @action
  async save() {
    if (this.saveDisabled) {
      return;
    }
    this.error = undefined;
    this.success = undefined;
    if (JSON.stringify(this.navigationItems) !== this.originalNavigation) {
      this.error = i18n(
        themePrefix("brand_navigation.icon_colors.navigation_changed")
      );
      return;
    }
    let items;
    let values;
    try {
      items = preserveLegacyIconColors(this.navigationItems);
      for (const [key, draft] of Object.entries(this.drafts)) {
        if (!/^\d+(?::\d+)?$/.test(key)) {
          throw new Error(
            i18n(themePrefix("brand_navigation.icon_colors.navigation_changed"))
          );
        }
        const [index, childIndex] = key.split(":").map(Number);
        const item =
          childIndex === undefined
            ? items[index]
            : items[index]?.children?.[childIndex];
        if (!item) {
          throw new Error(
            i18n(themePrefix("brand_navigation.icon_colors.navigation_changed"))
          );
        }
        Object.assign(item, draft);
        for (const prefix of ["icon_color", "icon_hover_color"]) {
          if (normalizeIconColor(item[prefix])) {
            item[prefix] = normalizeIconColor(item[prefix]);
          }
        }
      }
      values = prepareThemeSettingsImport(
        this.args.theme,
        createBundle({ navigation_items: items })
      );
    } catch (error) {
      this.error = error.message;
      return;
    }
    this.saving = true;
    this.args.onSavingChange(true);
    try {
      await persistThemeSettings(this.args.theme.id, values, ajax);
      if (this.isDestroying || this.isDestroyed) {
        return;
      }
      if (JSON.stringify(this.navigationItems) !== this.originalNavigation) {
        this.error = i18n(
          themePrefix("brand_navigation.icon_colors.changed_while_saving")
        );
        return;
      }
      this.nativeSetting.set("value", items);
      this.drafts = {};
      this.originalNavigation = undefined;
      this.success = i18n(themePrefix("brand_navigation.icon_colors.saved"));
    } catch (error) {
      if (!this.isDestroying && !this.isDestroyed) {
        this.error =
          error.jqXHR?.responseJSON?.errors?.join?.(" ") ||
          error.message ||
          i18n(themePrefix("brand_navigation.icon_colors.save_error"));
      }
    } finally {
      if (!this.isDestroying && !this.isDestroyed) {
        this.saving = false;
      }
      this.args.onSavingChange(false);
    }
  }

  <template>
    {{#if this.supported}}
      <section
        class="brand-navigation-icon-colors"
        {{didInsert this.observeNavigation}}
        {{didUpdate this.observeNavigation @theme @theme.settings}}
      >
        <h3>{{i18n (themePrefix "brand_navigation.icon_colors.title")}}</h3>
        <p>{{i18n (themePrefix "brand_navigation.icon_colors.description")}}</p>
        {{#each this.rows key="key" as |row|}}
          <fieldset
            disabled={{this.busy}}
            class="brand-navigation-icon-colors__item"
          >
            <legend>{{row.label}} — {{row.surface}}</legend>
            {{#each row.states key="key" as |state|}}
              <div class="brand-navigation-icon-colors__state">
                <strong>{{state.title}}</strong>
                <label>
                  <span>{{i18n
                      (themePrefix "brand_navigation.icon_colors.source")
                    }}</span>
                  <select
                    aria-label={{state.sourceLabel}}
                    data-key={{row.key}}
                    data-prefix={{state.prefix}}
                    data-field="mode"
                    {{on "change" this.change}}
                  >
                    {{#each state.options as |choice|}}
                      <option
                        value={{choice.value}}
                        selected={{choice.selected}}
                      >{{choice.label}}</option>
                    {{/each}}
                  </select>
                </label>
                {{#if state.custom}}
                  <label>
                    <span>{{i18n
                        (themePrefix "brand_navigation.icon_colors.picker")
                      }}</span>
                    <input
                      type="color"
                      aria-label={{state.pickerLabel}}
                      value={{state.pickerValue}}
                      data-key={{row.key}}
                      data-prefix={{state.prefix}}
                      data-field="color"
                      {{on "input" this.change}}
                    />
                  </label>
                  <label>
                    <span>{{i18n
                        (themePrefix "brand_navigation.icon_colors.hex")
                      }}</span>
                    <input
                      type="text"
                      aria-label={{state.hexLabel}}
                      value={{state.value}}
                      maxlength="7"
                      placeholder="#1185FE"
                      spellcheck="false"
                      data-key={{row.key}}
                      data-prefix={{state.prefix}}
                      data-field="color"
                      {{on "input" this.change}}
                    />
                  </label>
                {{else if state.brandValue}}
                  <span>{{state.brandValue}}</span>
                {{else}}
                  <span>{{i18n
                      (themePrefix
                        "brand_navigation.icon_colors.theme_fallback"
                      )
                    }}</span>
                {{/if}}
              </div>
            {{/each}}
          </fieldset>
        {{else}}
          <p>{{i18n (themePrefix "brand_navigation.icon_colors.empty")}}</p>
        {{/each}}
        <DButton
          @action={{this.save}}
          @disabled={{this.saveDisabled}}
          @isLoading={{this.saving}}
          @label={{themePrefix "brand_navigation.icon_colors.save"}}
          class="btn-primary"
        />
        <DButton
          @action={{this.cancel}}
          @disabled={{this.busy}}
          @label={{themePrefix "brand_navigation.icon_colors.cancel"}}
          class="btn-default"
        />
        {{#if this.error}}<div
            class="alert alert-error"
            role="alert"
          >{{this.error}}</div>{{/if}}
        {{#if this.success}}<div
            class="alert alert-success"
            role="status"
            aria-live="polite"
          >{{this.success}}</div>{{/if}}
      </section>
    {{/if}}
  </template>
}
