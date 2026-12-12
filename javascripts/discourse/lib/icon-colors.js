export const ICON_COLOR_MODES = new Set(["theme", "brand", "custom"]);

export function iconColorModeInputValue(name, value) {
  if (
    (name === "icon_color_mode" || name === "icon_hover_color_mode") &&
    (value == null || value === "")
  ) {
    return "theme";
  }
  return value;
}

export const SOCIAL_ICON_COLORS = Object.freeze({
  bluesky: "#1185FE",
  discord: "#5865F2",
  facebook: "#0866FF",
  github: "#181717",
  instagram: "#FF0069",
  mastodon: "#6364FF",
  reddit: "#FF4500",
  twitch: "#9146FF",
  "x-twitter": "#000000",
  youtube: "#FF0000",
});

export function normalizeIconColor(value) {
  if (typeof value !== "string") {
    return undefined;
  }
  const hex = value.trim().replace(/^#/, "");
  return /^[0-9a-f]{6}$/i.test(hex) ? `#${hex.toUpperCase()}` : undefined;
}

export function socialIconColor(icon) {
  if (typeof icon !== "string") {
    return undefined;
  }
  const name = icon
    .replace(/^(?:fab-|fa-brands-|fa-)/, "")
    .replace(/^square-/, "")
    .replace(/-square$/, "")
    .replace(/^github-alt$/, "github")
    .replace(/^facebook-f$/, "facebook")
    .replace(/^reddit-alien$/, "reddit");
  return Object.hasOwn(SOCIAL_ICON_COLORS, name)
    ? SOCIAL_ICON_COLORS[name]
    : undefined;
}

export function resolvedIconColor(item, state = "normal") {
  const prefix = state === "hover" ? "icon_hover_color" : "icon_color";
  switch (item?.[`${prefix}_mode`]) {
    case "brand":
      return socialIconColor(item.icon);
    case "custom":
      return normalizeIconColor(item[prefix]);
    default:
      return undefined;
  }
}

export function iconColorStyle(item) {
  return (
    [
      ["--brand-navigation-item-icon-color", resolvedIconColor(item)],
      [
        "--brand-navigation-item-icon-hover-color",
        resolvedIconColor(item, "hover"),
      ],
    ]
      .filter(([, value]) => value)
      .map(([property, value]) => `${property}: ${value};`)
      .join(" ") || undefined
  );
}

export function preserveLegacyIconColors(items) {
  if (!Array.isArray(items)) {
    return items;
  }
  return items.map((item) => {
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      return item;
    }
    // Omitted modes already inherit Theme colors. Keep them omitted so legacy
    // imports and unrelated color edits do not grow near-limit settings.
    return {
      ...item,
      ...(Array.isArray(item.children)
        ? { children: preserveLegacyIconColors(item.children) }
        : {}),
    };
  });
}
