import { preserveLegacyIconColors } from "./icon-colors.js";
const UNIQUE_SCHEMA_NAME = "brand_navigation_item_v1";
const UNIQUE_CHILD_SCHEMA_NAME = "brand_navigation_child_v1";
const COMPONENT_SETTING_SIGNATURE = [
  "brand_presentation",
  "custom_font_awesome_icons",
  "mobile_mode",
  "navigation_items",
  "submenu_text_color",
];

export function isBrandNavigationTheme(theme) {
  if (theme?.component !== true || !Array.isArray(theme.settings)) {
    return false;
  }

  const settingNames = new Set(
    theme.settings.map((setting) => setting?.setting).filter(Boolean)
  );

  return COMPONENT_SETTING_SIGNATURE.every((name) => settingNames.has(name));
}

export function prepareThemeSettingsImport(theme, bundle) {
  const values = {};

  for (const [name, value] of Object.entries(bundle.settings)) {
    const setting = theme.settings.find(
      (candidate) => candidate.setting === name
    );

    if (!setting) {
      throw new Error(`This component does not define setting ${name}.`);
    }

    let importedValue = value;
    if (name === "navigation_items" && Array.isArray(value)) {
      if (supportsIconColors(setting)) {
        importedValue = preserveLegacyIconColors(value);
      } else if (value.some(hasIconColorFields)) {
        throw new Error(
          "Update this component before importing individual icon colors."
        );
      }
    }
    values[name] = themeSettingValue(name, importedValue);
  }

  return values;
}

export function snapshotPlainData(value) {
  return JSON.parse(JSON.stringify(value));
}

export async function persistThemeSettings(themeId, settings, request) {
  const submittedSettings = snapshotPlainData(settings);

  await request(`/admin/themes/${themeId}.json`, {
    type: "PUT",
    data: { theme: { settings: submittedSettings } },
  });

  return submittedSettings;
}

export function isBrandNavigationObjectsEditor(args) {
  return (
    args?.setting?.setting === "navigation_items" &&
    args?.schema?.name === UNIQUE_SCHEMA_NAME
  );
}

export function brandNavigationEditorSchema(
  args,
  labels,
  resolvedSchema = args?.schema
) {
  if (!isBrandNavigationObjectsEditor(args)) {
    return resolvedSchema;
  }

  // Core uses schema names as display labels. Keep its original identity and
  // the persisted schema untouched; only the editor's view gets friendly names.
  const schema = snapshotPlainData(resolvedSchema);
  if (schema.name === UNIQUE_SCHEMA_NAME) {
    schema.name = labels.menuItem;
  } else if (schema.name === UNIQUE_CHILD_SCHEMA_NAME) {
    schema.name = labels.submenuItem;
  }

  const childSchema = schema.properties?.children?.schema;
  if (childSchema?.name === UNIQUE_CHILD_SCHEMA_NAME) {
    childSchema.name = labels.submenuItem;
  }

  for (const itemSchema of [schema, childSchema]) {
    for (const name of ["icon_color_mode", "icon_hover_color_mode"]) {
      const field = itemSchema?.properties?.[name];
      if (field?.type === "enum") {
        field.required = true;
      }
    }
  }

  return schema;
}
import { themeSettingValue } from "./configuration-bundle.js";

export function supportsIconColors(setting) {
  const properties = setting?.objects_schema?.properties;
  const childProperties = properties?.children?.schema?.properties;
  return [properties, childProperties].every((fields) =>
    [
      "icon_color_mode",
      "icon_color",
      "icon_hover_color_mode",
      "icon_hover_color",
    ].every((name) => fields && Object.hasOwn(fields, name))
  );
}

function hasIconColorFields(item) {
  return (
    item &&
    typeof item === "object" &&
    ([
      "icon_color_mode",
      "icon_color",
      "icon_hover_color_mode",
      "icon_hover_color",
    ].some((name) => Object.hasOwn(item, name)) ||
      (Array.isArray(item.children) && item.children.some(hasIconColorFields)))
  );
}
