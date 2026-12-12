import assert from "node:assert/strict";
import test from "node:test";
import {
  prepareThemeSettingsImport,
  supportsIconColors,
} from "../../javascripts/discourse/lib/brand-navigation-admin.js";
import {
  createBundle,
  serializeBundle,
  validateBundle,
  validateNavigationItems,
} from "../../javascripts/discourse/lib/configuration-bundle.js";
import {
  iconColorModeInputValue,
  iconColorStyle,
  normalizeIconColor,
  preserveLegacyIconColors,
  resolvedIconColor,
  socialIconColor,
} from "../../javascripts/discourse/lib/icon-colors.js";
import migrate from "../../migrations/settings/0001-preserve-existing-icon-colors.js";

test("cleared native icon color sources save as Theme even without an icon", () => {
  for (const name of ["icon_color_mode", "icon_hover_color_mode"]) {
    for (const cleared of ["", null, undefined]) {
      const item = {
        label: "Products",
        url: "/products",
        presentation: "label_only",
        [name]: iconColorModeInputValue(name, cleared),
      };
      assert.equal(item[name], "theme");
      assert.deepEqual(validateNavigationItems([item]), []);
      assert.equal(iconColorStyle(item), undefined);
    }
    for (const explicit of ["theme", "brand", "custom", "invalid"]) {
      assert.equal(iconColorModeInputValue(name, explicit), explicit);
    }
    assert.ok(
      validateNavigationItems([
        { label: "Products", url: "/products", [name]: "invalid" },
      ]).length
    );
  }
  assert.equal(iconColorModeInputValue("icon_color", ""), "");
  assert.equal(iconColorModeInputValue("label", null), null);
  assert.equal(iconColorModeInputValue("link_mode", ""), "");
});

test("known social icons resolve their brand swatch and aliases", () => {
  assert.equal(socialIconColor("fab-bluesky"), "#1185FE");
  assert.equal(socialIconColor("square-github"), "#181717");
  assert.equal(socialIconColor("github-alt"), "#181717");
  assert.equal(socialIconColor("globe"), undefined);
  assert.equal(socialIconColor("constructor"), undefined);
  assert.equal(socialIconColor("__proto__"), undefined);
});

test("legacy items and Theme mode create no color override", () => {
  assert.equal(iconColorStyle({ icon: "fab-bluesky" }), undefined);
  assert.equal(
    iconColorStyle({ icon: "fab-bluesky", icon_color_mode: "theme" }),
    undefined
  );
  assert.equal(
    iconColorStyle({ icon: "globe", icon_color_mode: "brand" }),
    undefined
  );
});

test("normal and hover/focus modes resolve independently", () => {
  const item = {
    icon: "fab-bluesky",
    icon_color_mode: "brand",
    icon_hover_color_mode: "custom",
    icon_hover_color: "aabbcc",
  };
  assert.equal(resolvedIconColor(item), "#1185FE");
  assert.equal(resolvedIconColor(item, "hover"), "#AABBCC");
  assert.equal(
    iconColorStyle(item),
    "--brand-navigation-item-icon-color: #1185FE; --brand-navigation-item-icon-hover-color: #AABBCC;"
  );
  item.icon_hover_color_mode = "theme";
  assert.equal(resolvedIconColor(item, "hover"), undefined);
});

test("only normalized six-digit hex values reach inline styles", () => {
  assert.equal(normalizeIconColor("abcdef"), "#ABCDEF");
  for (const value of [
    "#abc",
    "red",
    "url(example)",
    "#123456;display:none",
    null,
    {},
    123456,
  ]) {
    assert.equal(normalizeIconColor(value), undefined);
    assert.equal(
      iconColorStyle({ icon_color_mode: "custom", icon_color: value }),
      undefined
    );
  }
});

test("legacy preservation keeps appearance, order and explicit choices without mutating input", () => {
  const original = [
    {
      label: "Parent",
      icon: "fab-bluesky",
      url: "/",
      children: [{ label: "Child", icon: "fab-github", url: "/latest" }],
    },
    {
      label: "Modern",
      url: "/new",
      icon_color_mode: "brand",
      icon_hover_color_mode: "custom",
      icon_hover_color: "#ABCDEF",
    },
  ];
  const before = JSON.stringify(original);
  const updated = preserveLegacyIconColors(original);
  assert.equal(JSON.stringify(original), before);
  assert.deepEqual(
    updated.map((item) => item.label),
    ["Parent", "Modern"]
  );
  assert.deepEqual(updated, original);
  assert.notEqual(updated[0], original[0]);
  assert.notEqual(updated[0].children[0], original[0].children[0]);
  assert.equal(iconColorStyle(updated[0]), undefined);
  assert.equal(iconColorStyle(updated[0].children[0]), undefined);
  assert.equal(updated[1].icon_color_mode, "brand");
  assert.equal(updated[1].icon_hover_color_mode, "custom");
  assert.equal(updated[1].icon_hover_color, "#ABCDEF");
});

test("native upgrade migration preserves legacy array and JSON settings", () => {
  for (const encode of [(value) => value, JSON.stringify]) {
    const navigation = [
      {
        label: "Bluesky",
        url: "https://bsky.app",
        icon: "fab-bluesky",
        children: [{ label: "Child", url: "/", icon: "fab-github" }],
      },
      {
        label: "Custom",
        url: "/latest",
        icon_color_mode: "brand",
        icon_hover_color_mode: "custom",
        icon_hover_color: "#ABCDEF",
      },
    ];
    const settings = new Map([
      ["navigation_items", encode(navigation)],
      ["brand_name", "Existing"],
    ]);
    const before = JSON.stringify([...settings]);
    assert.equal(migrate(settings), settings);
    assert.equal(JSON.stringify([...settings]), before);
    assert.equal(iconColorStyle(navigation[0]), undefined);
    assert.equal(iconColorStyle(navigation[0].children[0]), undefined);
    migrate(settings);
    assert.equal(JSON.stringify([...settings]), before);
  }
});

test("old imported navigation inherits colors while new bundle choices round-trip", () => {
  const legacy = [{ label: "Legacy", url: "/" }];
  const fields = Object.fromEntries(
    [
      "icon_color_mode",
      "icon_color",
      "icon_hover_color_mode",
      "icon_hover_color",
    ].map((key) => [key, {}])
  );
  const setting = {
    setting: "navigation_items",
    objects_schema: {
      properties: { ...fields, children: { schema: { properties: fields } } },
    },
  };
  const theme = { settings: [setting] };
  assert.equal(supportsIconColors(setting), true);
  assert.deepEqual(
    JSON.parse(
      prepareThemeSettingsImport(
        theme,
        createBundle({ navigation_items: legacy })
      ).navigation_items
    ),
    legacy
  );
  assert.deepEqual(legacy, [{ label: "Legacy", url: "/" }]);
  const item = {
    label: "Social",
    url: "/",
    icon: "fab-bluesky",
    icon_color_mode: "brand",
    icon_hover_color_mode: "custom",
    icon_hover_color: "#ABCDEF",
  };
  const bundle = createBundle({ navigation_items: [item] });
  assert.deepEqual(validateBundle(bundle), []);
  assert.deepEqual(
    JSON.parse(serializeBundle(bundle)).settings.navigation_items,
    [item]
  );
});

test("invalid item and child color sources and values are rejected", () => {
  for (const fields of [
    { icon_color_mode: "unknown" },
    { icon_color_mode: "custom", icon_color: "" },
    { icon_color_mode: "custom", icon_color: "#123456;" },
    { icon_hover_color_mode: "custom", icon_hover_color: "red" },
  ]) {
    const bundle = {
      format: "brand-navigation-settings",
      version: 1,
      settings: {
        navigation_items: [{ label: "Parent", url: "/", ...fields }],
      },
    };
    assert.ok(validateBundle(bundle).length > 0);
    bundle.settings.navigation_items = [
      {
        label: "Parent",
        url: "/",
        children: [{ label: "Child", url: "/latest", ...fields }],
      },
    ];
    assert.ok(validateBundle(bundle).length > 0);
  }
});

test("imports into older copies preserve legacy data and reject unsupported icon-color fields", () => {
  const theme = { settings: [{ setting: "navigation_items" }] };
  const legacy = [{ label: "Legacy", url: "/" }];
  assert.equal(supportsIconColors(theme.settings[0]), false);
  assert.deepEqual(
    JSON.parse(
      prepareThemeSettingsImport(
        theme,
        createBundle({ navigation_items: legacy })
      ).navigation_items
    ),
    legacy
  );
  assert.throws(
    () =>
      prepareThemeSettingsImport(
        theme,
        createBundle({
          navigation_items: [{ ...legacy[0], icon_color_mode: "brand" }],
        })
      ),
    /Update this component/
  );
});
