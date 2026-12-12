/* global themePrefix */

import { action } from "@ember/object";
import { scheduleOnce } from "@ember/runloop";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import {
  brandNavigationEditorSchema,
  isBrandNavigationObjectsEditor,
  isBrandNavigationTheme,
  snapshotPlainData,
} from "../lib/brand-navigation-admin";
import { validateNavigationItems } from "../lib/configuration-bundle";
import { iconColorModeInputValue } from "../lib/icon-colors";

export default {
  name: "brand-navigation-admin",

  initialize() {
    withPluginApi((api) => {
      api.modifyClass(
        "component:theme-setting-editor",
        (Superclass) =>
          class extends Superclass {
            async _save() {
              if (
                !isBrandNavigationTheme(this.args.model) ||
                !this.setting.setting.endsWith("_color")
              ) {
                return super._save(...arguments);
              }

              const setting = this.setting;
              const buffered = this.buffered;
              const submittedValue = buffered.get("value");
              const result = await super._save(...arguments);

              // Accept the value actually submitted, not a stale buffer restored
              // while the request was pending. Core's normal commit then uses
              // the same successful value, and Appearance observes that change.
              buffered.set("value", submittedValue);
              setting.set("value", submittedValue);
              return result;
            }
          },
        { ignoreMissing: true }
      );

      api.modifyClass(
        "component:schema-setting/editor",
        (Superclass) =>
          class extends Superclass {
            get fields() {
              const fields = super.fields;
              if (isBrandNavigationObjectsEditor(this.args)) {
                scheduleOnce("afterRender", this, this.showOrderingHelp);
              }
              return fields;
            }

            @action
            inputFieldChanged(field, value) {
              return super.inputFieldChanged(
                field,
                isBrandNavigationObjectsEditor(this.args)
                  ? iconColorModeInputValue(field.name, value)
                  : value
              );
            }

            @action
            addItem() {
              const result = super.addItem(...arguments);
              this.initializeNewIconColors();
              return result;
            }

            @action
            addChildItem() {
              const result = super.addChildItem(...arguments);
              this.initializeNewIconColors();
              return result;
            }

            initializeNewIconColors() {
              if (!isBrandNavigationObjectsEditor(this.args)) {
                return;
              }
              const item = this.activeData[this.activeIndex];
              for (const name of ["icon_color_mode", "icon_hover_color_mode"]) {
                if (
                  this.activeSchema.properties?.[name]?.default === "brand" &&
                  item[name] == null
                ) {
                  this.inputFieldChanged({ name }, "brand");
                }
              }
            }

            @action
            showOrderingHelp() {
              if (this.isDestroying || this.isDestroyed) {
                return;
              }

              const editors = document.querySelectorAll(
                ".schema-setting-editor"
              );
              if (editors.length !== 1) {
                return;
              }
              const editor = editors[0];
              const actions = editor.querySelector(
                ".schema-setting-editor__field-actions"
              );
              if (!actions) {
                return;
              }

              let hint = editor.querySelector(
                ".brand-navigation-ordering-hint"
              );
              if (!hint) {
                hint = document.createElement("p");
                hint.className = "description brand-navigation-ordering-hint";
                actions.before(hint);
              }
              hint.textContent = i18n(
                themePrefix("brand_navigation.editor.ordering_hint")
              );

              for (const direction of ["up", "down"]) {
                const button = actions.querySelector(
                  `.schema-setting-editor__move-${direction}-btn`
                );
                const label = i18n(
                  themePrefix(`brand_navigation.editor.move_${direction}`)
                );
                button?.setAttribute("title", label);
                button?.setAttribute("aria-label", label);
              }
            }

            brandNavigationViewSchema(schema) {
              if (!isBrandNavigationObjectsEditor(this.args)) {
                return schema;
              }

              return brandNavigationEditorSchema(
                this.args,
                {
                  menuItem: i18n(
                    themePrefix("brand_navigation.editor.menu_item")
                  ),
                  submenuItem: i18n(
                    themePrefix("brand_navigation.editor.submenu_item")
                  ),
                },
                schema
              );
            }

            get activeSchema() {
              return this.brandNavigationViewSchema(super.activeSchema);
            }

            @action
            generateSchemaTitle(object, schema, index) {
              return super.generateSchemaTitle(
                object,
                this.brandNavigationViewSchema(schema),
                index
              );
            }

            @action
            showSaveError() {
              if (this.isDestroying || this.isDestroyed) {
                return;
              }
              const editors = document.querySelectorAll(
                ".schema-setting-editor"
              );
              if (editors.length !== 1) {
                return;
              }
              const message = editors[0].querySelector(
                ".schema-setting-editor__errors .alert"
              );
              if (message) {
                message.setAttribute("role", "alert");
                message.setAttribute("tabindex", "-1");
                message.focus({ preventScroll: true });
                message.scrollIntoView({ block: "center" });
              }
            }

            @action
            async saveChanges() {
              if (!isBrandNavigationObjectsEditor(this.args)) {
                return super.saveChanges(...arguments);
              }

              this.saveButtonDisabled = true;
              this.validationErrorMessage = undefined;

              try {
                const submittedData = snapshotPlainData(this.data);
                const errors = validateNavigationItems(submittedData);

                if (errors.length) {
                  this.validationErrorMessage = errors.join(" ");
                  return;
                }

                const result = await this.args.setting.updateSetting(
                  this.args.id,
                  submittedData
                );

                if (result) {
                  this.args.setting.set(
                    "value",
                    result[this.args.setting.setting]
                  );
                }
              } catch (error) {
                this.validationErrorMessage =
                  error.jqXHR?.responseJSON?.errors?.[0] ||
                  i18n(themePrefix("brand_navigation.editor.save_error"));
              } finally {
                this.saveButtonDisabled = false;
                if (this.validationErrorMessage) {
                  scheduleOnce("afterRender", this, this.showSaveError);
                }
              }
            }
          },
        { ignoreMissing: true }
      );
    });
  },
};
