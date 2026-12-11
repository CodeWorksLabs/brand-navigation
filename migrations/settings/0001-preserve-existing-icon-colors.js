export default function migrate(settings) {
  // Missing modes already inherit Theme colors; keep legacy settings intact.
  return settings;
}
