import { trustHTML } from "@ember/template";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/**
 * Fixtures for the `DSelect` styleguide page.
 *
 * Every subject here is made up, or at least not something Discourse already has a select for:
 * spacecraft, birds, disciplines, observatories, mountains and observations rather than people,
 * tags, groups, time zones, locales and topics. A recipe covers each of those, and an example
 * about them would get copied instead of the recipe being used.
 *
 * The page is the only surface rendering `DSelect`, so its data is what a reader judges the
 * component by. Placeholder content ("Orange", "Option 1…5000") makes even a correct component
 * look unfinished, so the sets below are shaped to be worth reading.
 *
 * The set is built to span the dimensions the component actually stresses, not to be large:
 * label lengths from three characters to ninety, three writing systems and two RTL scripts,
 * optional fields present on some rows and absent on others, item states (disabled, action row,
 * unresolvable, restricted), set sizes of 4 / ~12 / ~15 / 5000, uneven group sizes, and counts
 * spanning single digits to five so a trailing column has visibly different widths.
 *
 * Anything needing translation or a store is exported as a *function*, not a constant: a
 * module-scope `i18n()` would run at import time, before locales are guaranteed to be loaded.
 *
 * LOAD-BEARING CONSTRAINTS. System specs read these exact shapes, and most break SILENTLY — the
 * assertion still passes while its intent has moved — so each one names the spec that depends
 * on it. Every constraint below is live; do not add one here that nothing consumes.
 *
 *   MOUNTAINS.length >= 15          large enough to scroll a panel
 *   ASYNC_BUTTON_DELAY === 1200     d_select_no_probe_spec: its `wait: 10` and `sleep 4` budget
 *   OBSERVATION_COUNT === 5000      d_select_windowed_list_spec: aria-setsize "5000", and
 *                                   reveal_to_index(4999) must reach exactly 4999
 *   "#4242" ends exactly one        d_select_paged_sources_spec: filtering must narrow to a
 *   observation                     single row. Any second occurrence breaks `count: 1`
 *   PAGE_SIZE === 50 over 5000      d_select_paged_sources_spec: the first response must be
 *                                   incomplete, so the source reports setsize -1 while paging
 *   EQUIPMENT has code "SEM-1"      d_select_showcases_spec: chip label assertion
 *   The mass spectrometer is booked d_select_showcases_spec: the equipment source lists a
 *   AND not pre-selected            booked instrument as a disabled option
 *   MOUNTAINS spans >= 2 scripts    smoke_test_spec: `.d-select__group-header` minimum: 2
 */

/** Rejects when `signal` aborts, otherwise resolves after `ms`. */
export function delay(signal, ms = 750) {
  return new Promise((resolve, reject) => {
    // `signal` is optional on purpose: the engine's resolve path may call a source without one
    // (`resolveSelection` defaults its options to `{}`), and a TypeError there is swallowed into
    // a silent "unresolved" row rather than surfacing.
    if (signal?.aborted) {
      return reject(signal.reason ?? new Error("Aborted"));
    }

    const timer = setTimeout(resolve, ms);

    signal?.addEventListener(
      "abort",
      () => {
        clearTimeout(timer);
        reject(signal.reason ?? new Error("Aborted"));
      },
      { once: true }
    );
  });
}

const ASYNC_BUTTON_DELAY = 1200;
const PAGE_SIZE = 50;
const OBSERVATION_COUNT = 5000;

/* Mountains, each named in its own language and script. The names are literals, not display
   strings, so they are not translated, and they carry four writing systems including right-to-left
   ones. That makes non-Latin text the page's ordinary content instead of a quarantined "hostile
   input" demo. */
export const MOUNTAINS = [
  { id: "mont-blanc", name: "Mont Blanc", script: "latin" },
  { id: "matterhorn", name: "Matterhorn", script: "latin" },
  { id: "aconcagua", name: "Aconcagua", script: "latin" },
  { id: "kilimanjaro", name: "Kilimanjaro", script: "latin" },
  { id: "zugspitze", name: "Zugspitze", script: "latin" },
  { id: "agri-dagi", name: "Ağrı Dağı", script: "latin" },
  { id: "pico-da-neblina", name: "Pico da Neblina", script: "latin" },
  { id: "rysy", name: "Rysy", script: "latin" },
  { id: "etna", name: "Etna", script: "latin" },
  { id: "elbrus", name: "Эльбрус", script: "cyrillic" },
  { id: "kazbek", name: "Казбек", script: "cyrillic" },
  { id: "fuji", name: "富士山", script: "cjk" },
  { id: "hallasan", name: "한라산", script: "cjk" },
  { id: "taishan", name: "泰山", script: "cjk" },
  { id: "hermon", name: "جبل الشيخ", script: "rtl" },
  { id: "meron", name: "הר מירון", script: "rtl" },
];

/* Glyphs are drawn from an SVG rather than loaded as images, so screenshots never capture a blank
   while an image loads.

   Optional fields are deliberately uneven: a couple carry a status, one has no mission at all, one
   name is long enough to wrap. A set where every row has every field is the tell of a mock. */
export const SPACECRAFT = [
  {
    id: 301,
    code: "hubble",
    name: "Hubble Space Telescope",
    mission: "Optical observatory",
    glyphColors: ["#1F3B73", "#8FB3E8", "#E8C170"],
  },
  {
    id: 302,
    code: "webb",
    name: "James Webb Space Telescope",
    mission: "Infrared observatory",
    glyphColors: ["#6B3A1F", "#E8A55B", "#F4D98B"],
  },
  {
    id: 303,
    code: "juno",
    name: "Juno",
    mission: "Jupiter orbiter",
    glyphColors: ["#7A4B2A", "#D9A877", "#F1E1C4"],
    status: "In safe mode until Friday",
    statusIcon: "triangle-exclamation",
  },
  {
    id: 304,
    code: "perseverance",
    name: "Perseverance",
    mission: "Mars rover",
    glyphColors: ["#8C2F1B", "#D2694A", "#F0B08F"],
  },
  {
    id: 305,
    code: "voyager",
    name: "Voyager 1",
    mission: "Interstellar probe",
    glyphColors: ["#22223B", "#6C6C9C", "#C9C9E8"],
  },
  {
    id: 306,
    code: "horizons",
    name: "New Horizons",
    mission: "Kuiper belt flyby",
    glyphColors: ["#3D2C5E", "#A88BD6", "#E7D9FA"],
  },
  {
    id: 307,
    code: "opportunity",
    name: "Opportunity",
    mission: "Mars rover",
    glyphColors: ["#5E6B78", "#C77A5B", "#E9C4A8"],
    // Not pre-selected anywhere, and retired, so the fleet lists it disabled.
    retired: true,
  },
  {
    id: 308,
    code: "rosetta",
    name: "Rosetta",
    mission: "Comet orbiter",
    glyphColors: ["#2F4F4F", "#7FA7A0", "#D7E8E3"],
  },
  // The long-name row. Nothing else on the page forces a two-line name to wrap inside a row or
  // truncate inside a chip.
  {
    id: 309,
    code: "soho",
    name: "Solar and Heliospheric Observatory",
    mission: "Solar observatory",
    glyphColors: ["#7A3E00", "#F29E38", "#FFE08A"],
    status: "Recalibrating instruments",
    statusIcon: "gauge",
  },
  {
    id: 310,
    code: "ingenuity",
    name: "Ingenuity",
    glyphColors: ["#4A4A4A", "#B5B5B5", "#E6E6E6"],
  },
  {
    id: 311,
    code: "chandra",
    name: "Chandra X-ray Observatory",
    mission: "X-ray observatory",
    glyphColors: ["#16325C", "#5D8ED9", "#BCD4F5"],
  },
  {
    id: 312,
    code: "parker",
    name: "Parker Solar Probe",
    mission: "Solar probe",
    glyphColors: ["#5C1A1A", "#E0683C", "#FFC266"],
    status: "Perihelion on Monday",
    statusIcon: "sun",
  },
].map(({ glyphColors, ...craft }) => ({
  ...craft,
  glyphStyle: trustHTML(
    `--glyph-sky: ${glyphColors[0]}; --glyph-planet: ${glyphColors[1]}; --glyph-ring: ${glyphColors[2]}`
  ),
}));

/* Deliberately uneven: four, three and one. Equal groups make a header look decorative, because
   a reader cannot tell the grouping from the ordering. Opportunity is the only retired craft, so
   it is listed disabled, and the smallest group is also the one that proves a disabled option
   still renders under a header. */
export const FLEET = [
  { ...SPACECRAFT[0], kind: "observatories" },
  { ...SPACECRAFT[1], kind: "observatories" },
  { ...SPACECRAFT[8], kind: "observatories" },
  { ...SPACECRAFT[10], kind: "observatories" },
  { ...SPACECRAFT[2], kind: "planetary" },
  { ...SPACECRAFT[3], kind: "planetary" },
  { ...SPACECRAFT[5], kind: "planetary" },
  { ...SPACECRAFT[6], kind: "retired" },
].map((craft) =>
  selectOption(craft, { disabled: craft.retired ? true : undefined })
);

/** Fleet group labels, translated. A function rather than a constant so `i18n` runs at render.
 *  Keyed under the section rather than under a group, because more than one group renders it. */
export function fleetLabels() {
  return {
    observatories: i18n("styleguide.sections.select.fleet.observatories"),
    planetary: i18n("styleguide.sections.select.fleet.planetary"),
    retired: i18n("styleguide.sections.select.fleet.retired"),
  };
}

/** Display names for the writing systems `MOUNTAINS` are grouped by. */
export function scriptLabels() {
  return {
    latin: i18n("styleguide.sections.select.scripts.latin"),
    cyrillic: i18n("styleguide.sections.select.scripts.cyrillic"),
    cjk: i18n("styleguide.sections.select.scripts.cjk"),
    rtl: i18n("styleguide.sections.select.scripts.rtl"),
  };
}

/* Lab instruments for the equipment booking showcase. Codes are short on purpose, so a held
   set fits in chips while the row shows the full name and where the instrument lives. */
const EQUIPMENT = [
  {
    id: 201,
    code: "SEM-1",
    name: "Scanning electron microscope",
    room: "Imaging lab",
    icon: "crosshairs",
  },
  {
    id: 202,
    code: "CEN-2",
    name: "Benchtop centrifuge",
    room: "Wet lab B",
    icon: "rotate",
  },
  {
    id: 203,
    code: "PIP-4",
    name: "Pipette set",
    room: "Wet lab A",
    icon: "eye-dropper",
  },
  {
    id: 204,
    code: "INC-1",
    name: "Incubator",
    room: "Cell culture",
    icon: "temperature-three-quarters",
  },
  {
    id: 205,
    code: "PRN-3",
    name: "Resin 3D printer",
    room: "Workshop",
    icon: "cube",
  },
  {
    id: 206,
    code: "OSC-2",
    name: "Oscilloscope",
    room: "Electronics bench",
    icon: "signal",
  },
  // Not pre-selected, and booked: the source lists a booked instrument as disabled.
  {
    id: 207,
    code: "MS-1",
    name: "Mass spectrometer",
    room: "Analytics",
    icon: "flask",
    booked: true,
  },
  {
    id: 208,
    code: "FUM-1",
    name: "Fume hood",
    room: "Wet lab A",
    icon: "sliders",
  },
  {
    id: 209,
    code: "SPC-1",
    name: "Spectrophotometer",
    room: "Analytics",
    icon: "chart-bar",
  },
  {
    id: 210,
    code: "TEL-1",
    name: "Rooftop telescope",
    room: "Observatory",
    icon: "moon",
  },
];

/* Birds and how often each was sighted. Counts run from five digits to one so a trailing count
   column has visibly different widths, and one name is long enough to truncate. */
/* Birds with sighting counts. `icon` is where each one is usually seen. */
export const BIRDS = [
  { slug: "robin", label: "Robin", count: 12483, icon: "seedling" },
  { slug: "barn-owl", label: "Barn owl", count: 3094, icon: "moon" },
  { slug: "kingfisher", label: "Kingfisher", count: 871, icon: "water" },
  { slug: "grey-heron", label: "Grey heron", count: 455, icon: "water" },
  { slug: "swift", label: "Swift", count: 242, icon: "wind" },
  { slug: "nightjar", label: "Nightjar", count: 130, icon: "moon" },
  { slug: "goldcrest", label: "Goldcrest", count: 76, icon: "tree" },
  { slug: "hoopoe", label: "Hoopoe", count: 41, icon: "sun" },
  { slug: "waxwing", label: "Waxwing", count: 28, icon: "tree" },
  { slug: "bearded-tit", label: "Bearded tit", count: 17, icon: "leaf" },
  {
    slug: "black-throated-blue-warbler",
    label: "Black-throated blue warbler",
    count: 9,
    icon: "tree",
  },
  { slug: "wryneck", label: "Wryneck", count: 3, icon: "tree" },
];

/* Research disciplines. The trailing element here is a pill rather than a number, which is a
   different shape from the bird and observation rows. Core disciplines can't be dropped, which is
   what the locked-value examples lean on. */
export const DISCIPLINES = [
  { id: 1, name: "Astronomy", icon: "moon", projects: 4, core: true },
  { id: 2, name: "Chemistry", icon: "flask", projects: 11, core: true },
  { id: 3, name: "Electronics", icon: "plug", projects: 15, core: true },
  { id: 11, name: "Cartography", icon: "earth-americas", projects: 9 },
  { id: 12, name: "Optics", icon: "eye", projects: 63 },
  { id: 13, name: "Robotics", icon: "robot", projects: 428 },
  { id: 14, name: "Field work", icon: "location-dot", projects: 137 },
];

function currentOffsetMinutes(timeZone, now) {
  const name = new Intl.DateTimeFormat("en-US", {
    timeZone,
    timeZoneName: "longOffset",
  })
    .formatToParts(now)
    .find((part) => part.type === "timeZoneName").value;

  if (name === "GMT") {
    return 0;
  }

  const [, sign, hours, minutes] = name.match(/^GMT([+-])(\d{2}):(\d{2})$/);
  const magnitude = Number(hours) * 60 + Number(minutes);
  return sign === "-" ? -magnitude : magnitude;
}

function offsetLabel(offsetMinutes) {
  if (offsetMinutes === 0) {
    return "0";
  }

  const sign = offsetMinutes < 0 ? "-" : "+";
  const magnitude = Math.abs(offsetMinutes);
  const hours = Math.floor(magnitude / 60);
  const minutes = magnitude % 60;

  return `${sign}${hours}${minutes ? `:${String(minutes).padStart(2, "0")}` : ""}`;
}

/* Observatories, each in its real time zone so the local time and offset are computed, not made
   up. Several share an offset, which keeps the divider example from separating every row. */
const TIMEZONE_NOW = new Date();

export const OBSERVATORIES = [
  { id: "mauna-kea", name: "Mauna Kea", timeZone: "Pacific/Honolulu" },
  { id: "haleakala", name: "Haleakalā", timeZone: "Pacific/Honolulu" },
  { id: "mount-wilson", name: "Mount Wilson", timeZone: "America/Los_Angeles" },
  { id: "lick", name: "Lick", timeZone: "America/Los_Angeles" },
  { id: "palomar", name: "Palomar", timeZone: "America/Los_Angeles" },
  { id: "kitt-peak", name: "Kitt Peak", timeZone: "America/Phoenix" },
  { id: "lowell", name: "Lowell", timeZone: "America/Phoenix" },
  { id: "mcdonald", name: "McDonald", timeZone: "America/Chicago" },
  { id: "yerkes", name: "Yerkes", timeZone: "America/Chicago" },
  { id: "green-bank", name: "Green Bank", timeZone: "America/New_York" },
  { id: "arecibo", name: "Arecibo", timeZone: "America/Puerto_Rico" },
  { id: "paranal", name: "Paranal", timeZone: "America/Santiago" },
  { id: "la-silla", name: "La Silla", timeZone: "America/Santiago" },
  { id: "cerro-tololo", name: "Cerro Tololo", timeZone: "America/Santiago" },
  {
    id: "el-leoncito",
    name: "El Leoncito",
    timeZone: "America/Argentina/San_Juan",
  },
  {
    id: "roque-de-los-muchachos",
    name: "Roque de los Muchachos",
    timeZone: "Atlantic/Canary",
  },
  { id: "teide", name: "Teide", timeZone: "Atlantic/Canary" },
  { id: "greenwich", name: "Greenwich", timeZone: "Europe/London" },
  { id: "jodrell-bank", name: "Jodrell Bank", timeZone: "Europe/London" },
  { id: "calar-alto", name: "Calar Alto", timeZone: "Europe/Madrid" },
  { id: "pic-du-midi", name: "Pic du Midi", timeZone: "Europe/Paris" },
  { id: "effelsberg", name: "Effelsberg", timeZone: "Europe/Berlin" },
  { id: "sutherland", name: "Sutherland", timeZone: "Africa/Johannesburg" },
  { id: "byurakan", name: "Byurakan", timeZone: "Asia/Yerevan" },
  { id: "mount-abu", name: "Mount Abu", timeZone: "Asia/Kolkata" },
  { id: "hanle", name: "Hanle", timeZone: "Asia/Kolkata" },
  { id: "devasthal", name: "Devasthal", timeZone: "Asia/Kolkata" },
  { id: "xinglong", name: "Xinglong", timeZone: "Asia/Shanghai" },
  { id: "fast", name: "FAST", timeZone: "Asia/Shanghai" },
  { id: "nobeyama", name: "Nobeyama", timeZone: "Asia/Tokyo" },
  { id: "okayama", name: "Okayama", timeZone: "Asia/Tokyo" },
  { id: "siding-spring", name: "Siding Spring", timeZone: "Australia/Sydney" },
  { id: "parkes", name: "Parkes", timeZone: "Australia/Sydney" },
  { id: "mount-john", name: "Mount John", timeZone: "Pacific/Auckland" },
]
  .map((site) => {
    const offsetMinutes = currentOffsetMinutes(site.timeZone, TIMEZONE_NOW);

    return {
      ...site,
      offsetMinutes,
      offset: offsetLabel(offsetMinutes),
    };
  })
  .sort(
    (left, right) =>
      left.offsetMinutes - right.offsetMinutes ||
      left.name.localeCompare(right.name)
  );

/** Topic visibility levels as options, each with its own glyph and a one-line consequence. */
export function topicVisibilities() {
  const t = (key) => i18n(`styleguide.sections.select.topic_visibility.${key}`);

  return [
    ["public", "globe"],
    ["unlisted", "eye-slash"],
    ["members", "users"],
    ["private", "lock"],
  ].map(([id, icon]) =>
    selectOption(
      { id, icon, title: t(id) },
      { description: t(`${id}_description`) }
    )
  );
}

/**
 * Telescope tracking modes as options, translated, with one disabled option and one action.
 *
 * A function rather than a constant because the titles and descriptions are translated.
 *
 * @param {Function} [onCalibrate] - run by the action, which selects nothing.
 */
export function trackingModes(onCalibrate) {
  // Keyed under the section, not a group: the hero and several examples render these, so they are
  // data rather than one card's copy.
  const t = (key) => i18n(`styleguide.sections.select.tracking_modes.${key}`);

  const mode = (name, icon, settings = {}) =>
    selectOption(
      { mode: name, icon, title: t(name) },
      { description: t(`${name}_description`), ...settings }
    );

  return [
    mode("parked", "power-off"),
    mode("sidereal", "star"),
    mode("lunar", "far-moon"),
    mode("solar", "sun"),
    mode("satellite", "rocket", { disabled: true }),
    selectOption(
      { mode: "calibrate", title: t("calibrate") },
      {
        description: t("calibrate_description"),
        icon: "crosshairs",
        onSelect: onCalibrate,
      }
    ),
  ];
}

/**
 * Topic sort orders as plain records, each with a glyph and a one-line summary in its own fields,
 * the way a server would send them.
 */
export function sortOrders() {
  const t = (key) => i18n(`styleguide.sections.select.sort_orders.${key}`);

  return [
    ["latest", "far-clock"],
    ["top", "arrow-up"],
    ["replies", "far-comment"],
    ["likes", "heart"],
  ].map(([id, icon]) => ({
    id,
    icon,
    name: t(id),
    summary: t(`${id}_summary`),
  }));
}

/* Observations. Synthesised rather than "Option N" so the windowed list, both paging demos and
   the minimum-query demo all read as a real log. Each bank advances by a different stride so the
   combinations vary across pages. The `#<id>` suffix keeps every name unique, which is what lets
   the cursor-source spec narrow to a single row. */
const OBSERVATION_VERBS = [
  "Imaging",
  "Tracking",
  "Measuring",
  "Sketching",
  "Timing",
  "Photographing",
  "Mapping",
  "Logging",
  "Spotting",
  "Charting",
  "Recording",
  "Filming",
];

const OBSERVATION_SUBJECTS = [
  "the Orion Nebula",
  "Jupiter's moons",
  "a lunar eclipse",
  "the Andromeda Galaxy",
  "Saturn's rings",
  "the Pleiades",
  "a meteor shower",
  "sunspots",
  "the International Space Station",
  "Comet 12P",
  "the Ring Nebula",
  "Mars at opposition",
  "the Milky Way core",
  "a Venus transit",
  "the Crab Nebula",
  "noctilucent clouds",
  "the aurora",
  "Mercury at dusk",
  "a variable star",
  "the zodiacal light",
];

const OBSERVATION_CONDITIONS = [
  "from the rooftop",
  "through light cloud",
  "under a full moon",
  "with the new filter",
  "at high altitude",
  "before dawn",
  "from a dark-sky site",
  "in strong wind",
  "with a borrowed eyepiece",
  "after the storm",
  "",
  "",
];

let cachedObservations = null;

/** The 5,000-observation set, built once and shared by every example that pages through it. */
export function observations() {
  if (cachedObservations) {
    return cachedObservations;
  }

  cachedObservations = Array.from({ length: OBSERVATION_COUNT }, (_, index) => {
    const id = index + 1;
    const verb = OBSERVATION_VERBS[(index * 5) % OBSERVATION_VERBS.length];
    const subject =
      OBSERVATION_SUBJECTS[(index * 7) % OBSERVATION_SUBJECTS.length];
    const condition =
      OBSERVATION_CONDITIONS[(index * 11) % OBSERVATION_CONDITIONS.length];
    const title = [verb, subject, condition].filter(Boolean).join(" ");

    return {
      id,
      // The id suffix is what keeps every name unique.
      name: `${title} #${id}`,
    };
  });

  return cachedObservations;
}

function matches(item, filter, fields = ["name"]) {
  if (!filter) {
    return true;
  }

  return fields
    .map((field) => item[field] ?? "")
    .join(" ")
    .toLowerCase()
    .includes(filter.toLowerCase());
}

/**
 * Builds the API boundary used by the asynchronous select examples.
 *
 * @param {object} options
 * @param {Array} options.items
 * @param {Array<string>} [options.fields]
 * @param {"first"|"always"} [options.failOn]
 * @param {string} [options.message]
 * @param {number} [options.pageSize]
 * @param {number} [options.resolveDelayMs]
 * @param {"total"|"hasMore"|"none"} [options.report] - how the source describes what remains.
 * @param {number} [options.searchDelayMs]
 * @param {Function} [options.settings] - the option settings a search lists each record with.
 */
function createDataSource({
  items,
  fields = ["name"],
  failOn = null,
  message = "The source could not be reached.",
  pageSize = PAGE_SIZE,
  resolveDelayMs = 0,
  report = "total",
  searchDelayMs = 750,
  settings,
}) {
  let requests = 0;

  const search = async (
    filter,
    { signal, offset = 0, limit = pageSize } = {}
  ) => {
    await delay(signal, searchDelayMs);
    requests += 1;

    if (failOn === "always" || (failOn === "first" && requests === 1)) {
      throw new Error(message);
    }

    const filtered = items.filter((item) => matches(item, filter, fields));
    const list = (records) =>
      settings
        ? records.map((record) => selectOption(record, settings(record)))
        : records;

    if (report === "none") {
      return list(filtered);
    }

    const page = filtered.slice(offset, offset + limit);

    if (report === "hasMore") {
      return {
        options: list(page),
        hasMore: offset + page.length < filtered.length,
      };
    }

    return { options: list(page), total: filtered.length };
  };

  const findItem = (value) => items.find((item) => item.id === value);
  const findItems = (values) =>
    items.filter((item) => values.includes(item.id));

  const find = resolveDelayMs
    ? async (value, { signal } = {}) => {
        await delay(signal, resolveDelayMs);
        return findItem(value);
      }
    : findItem;

  const findMany = resolveDelayMs
    ? async (values, { signal } = {}) => {
        await delay(signal, resolveDelayMs);
        return findItems(values);
      }
    : findItems;

  const source = { find, findMany, search };

  if (failOn) {
    source.reset = () => (requests = 0);
  }

  return source;
}

export function createRetryingDisciplineApi() {
  return createDataSource({
    items: DISCIPLINES,
    failOn: "first",
    message: i18n("styleguide.sections.select.request_error"),
    report: "none",
  });
}

export function createRetryingSpacecraftApi() {
  return createDataSource({
    items: SPACECRAFT,
    failOn: "first",
    report: "none",
    searchDelayMs: 600,
  });
}

export const ACTIVITY_FILTERS = [
  { id: "all", name: "All activity" },
  { id: "following", name: "Topics I follow" },
  { id: "mentions", name: "Mentions" },
  { id: "unread", name: "Unread topics" },
];

export const EMAIL_TOPICS = [
  { id: "replies", name: "Replies" },
  { id: "mentions", name: "Mentions" },
  { id: "messages", name: "Personal messages" },
  { id: "badges", name: "New badges" },
  { id: "digest", name: "Activity summary" },
];

export const activityFilterApi = createDataSource({
  items: ACTIVITY_FILTERS,
  report: "none",
  searchDelayMs: ASYNC_BUTTON_DELAY,
});

export const cursorObservationApi = createDataSource({
  items: observations(),
  report: "hasMore",
  searchDelayMs: 900,
});

export const emptyApi = createDataSource({
  items: [],
  report: "none",
  searchDelayMs: 400,
});

export const fastObservationApi = createDataSource({
  items: observations(),
  report: "total",
  searchDelayMs: 120,
});

export const pagedObservationApi = createDataSource({
  items: observations(),
  report: "total",
  searchDelayMs: 900,
});

export const spacecraftApi = createDataSource({
  items: SPACECRAFT,
  report: "none",
  searchDelayMs: 400,
});

export const equipmentApi = createDataSource({
  items: EQUIPMENT,
  fields: ["name", "code", "room"],
  report: "none",
  resolveDelayMs: 500,
  searchDelayMs: 650,
  settings: (instrument) => ({
    disabled: instrument.booked ? true : undefined,
  }),
});

export const observatoryApi = createDataSource({
  items: OBSERVATORIES,
  report: "none",
  searchDelayMs: 400,
});

export const unavailableApi = createDataSource({
  items: [],
  failOn: "always",
  report: "none",
  searchDelayMs: 400,
});
