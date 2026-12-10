export default function migrate(settings) {
  const value = settings.get("navigation_items");
  let items = value;
  if (typeof value === "string") {
    try {
      items = JSON.parse(value);
    } catch {
      return settings;
    }
  }
  if (!Array.isArray(items)) {
    return settings;
  }
  const preserve = (entries) =>
    entries.map((item) => {
      if (!item || typeof item !== "object" || Array.isArray(item)) {
        return item;
      }
      return {
        ...item,
        icon_color_mode: item.icon_color_mode ?? "theme",
        icon_hover_color_mode: item.icon_hover_color_mode ?? "theme",
        ...(Array.isArray(item.children)
          ? { children: preserve(item.children) }
          : {}),
      };
    });
  settings.set("navigation_items", preserve(items));
  return settings;
}
