import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

/**
 * All 118 elements as symbol: [atomic number, name, family, standard atomic weight, state at room
 * temperature, period, group]. The weight is `null` for the radioactive elements that have no
 * standard atomic weight, and the group is `null` for the lanthanides and actinides. Families
 * follow the common classification, so the groups are as uneven as the real table.
 */
const ELEMENTS = {
  H: [1, "Hydrogen", "Nonmetals", "1.008", "gas", 1, 1],
  He: [2, "Helium", "Noble gases", "4.0026", "gas", 1, 18],
  Li: [3, "Lithium", "Alkali metals", "6.94", "solid", 2, 1],
  Be: [4, "Beryllium", "Alkaline earth metals", "9.0122", "solid", 2, 2],
  B: [5, "Boron", "Metalloids", "10.81", "solid", 2, 13],
  C: [6, "Carbon", "Nonmetals", "12.011", "solid", 2, 14],
  N: [7, "Nitrogen", "Nonmetals", "14.007", "gas", 2, 15],
  O: [8, "Oxygen", "Nonmetals", "15.999", "gas", 2, 16],
  F: [9, "Fluorine", "Halogens", "18.998", "gas", 2, 17],
  Ne: [10, "Neon", "Noble gases", "20.180", "gas", 2, 18],
  Na: [11, "Sodium", "Alkali metals", "22.990", "solid", 3, 1],
  Mg: [12, "Magnesium", "Alkaline earth metals", "24.305", "solid", 3, 2],
  Al: [13, "Aluminium", "Post-transition metals", "26.982", "solid", 3, 13],
  Si: [14, "Silicon", "Metalloids", "28.085", "solid", 3, 14],
  P: [15, "Phosphorus", "Nonmetals", "30.974", "solid", 3, 15],
  S: [16, "Sulfur", "Nonmetals", "32.06", "solid", 3, 16],
  Cl: [17, "Chlorine", "Halogens", "35.45", "gas", 3, 17],
  Ar: [18, "Argon", "Noble gases", "39.95", "gas", 3, 18],
  K: [19, "Potassium", "Alkali metals", "39.098", "solid", 4, 1],
  Ca: [20, "Calcium", "Alkaline earth metals", "40.078", "solid", 4, 2],
  Sc: [21, "Scandium", "Transition metals", "44.956", "solid", 4, 3],
  Ti: [22, "Titanium", "Transition metals", "47.867", "solid", 4, 4],
  V: [23, "Vanadium", "Transition metals", "50.942", "solid", 4, 5],
  Cr: [24, "Chromium", "Transition metals", "51.996", "solid", 4, 6],
  Mn: [25, "Manganese", "Transition metals", "54.938", "solid", 4, 7],
  Fe: [26, "Iron", "Transition metals", "55.845", "solid", 4, 8],
  Co: [27, "Cobalt", "Transition metals", "58.933", "solid", 4, 9],
  Ni: [28, "Nickel", "Transition metals", "58.693", "solid", 4, 10],
  Cu: [29, "Copper", "Transition metals", "63.546", "solid", 4, 11],
  Zn: [30, "Zinc", "Transition metals", "65.38", "solid", 4, 12],
  Ga: [31, "Gallium", "Post-transition metals", "69.723", "solid", 4, 13],
  Ge: [32, "Germanium", "Metalloids", "72.630", "solid", 4, 14],
  As: [33, "Arsenic", "Metalloids", "74.922", "solid", 4, 15],
  Se: [34, "Selenium", "Nonmetals", "78.971", "solid", 4, 16],
  Br: [35, "Bromine", "Halogens", "79.904", "liquid", 4, 17],
  Kr: [36, "Krypton", "Noble gases", "83.798", "gas", 4, 18],
  Rb: [37, "Rubidium", "Alkali metals", "85.468", "solid", 5, 1],
  Sr: [38, "Strontium", "Alkaline earth metals", "87.62", "solid", 5, 2],
  Y: [39, "Yttrium", "Transition metals", "88.906", "solid", 5, 3],
  Zr: [40, "Zirconium", "Transition metals", "91.224", "solid", 5, 4],
  Nb: [41, "Niobium", "Transition metals", "92.906", "solid", 5, 5],
  Mo: [42, "Molybdenum", "Transition metals", "95.95", "solid", 5, 6],
  Tc: [43, "Technetium", "Transition metals", null, "solid", 5, 7],
  Ru: [44, "Ruthenium", "Transition metals", "101.07", "solid", 5, 8],
  Rh: [45, "Rhodium", "Transition metals", "102.91", "solid", 5, 9],
  Pd: [46, "Palladium", "Transition metals", "106.42", "solid", 5, 10],
  Ag: [47, "Silver", "Transition metals", "107.87", "solid", 5, 11],
  Cd: [48, "Cadmium", "Transition metals", "112.41", "solid", 5, 12],
  In: [49, "Indium", "Post-transition metals", "114.82", "solid", 5, 13],
  Sn: [50, "Tin", "Post-transition metals", "118.71", "solid", 5, 14],
  Sb: [51, "Antimony", "Metalloids", "121.76", "solid", 5, 15],
  Te: [52, "Tellurium", "Metalloids", "127.60", "solid", 5, 16],
  I: [53, "Iodine", "Halogens", "126.90", "solid", 5, 17],
  Xe: [54, "Xenon", "Noble gases", "131.29", "gas", 5, 18],
  Cs: [55, "Caesium", "Alkali metals", "132.91", "solid", 6, 1],
  Ba: [56, "Barium", "Alkaline earth metals", "137.33", "solid", 6, 2],
  La: [57, "Lanthanum", "Lanthanides", "138.91", "solid", 6, null],
  Ce: [58, "Cerium", "Lanthanides", "140.12", "solid", 6, null],
  Pr: [59, "Praseodymium", "Lanthanides", "140.91", "solid", 6, null],
  Nd: [60, "Neodymium", "Lanthanides", "144.24", "solid", 6, null],
  Pm: [61, "Promethium", "Lanthanides", null, "solid", 6, null],
  Sm: [62, "Samarium", "Lanthanides", "150.36", "solid", 6, null],
  Eu: [63, "Europium", "Lanthanides", "151.96", "solid", 6, null],
  Gd: [64, "Gadolinium", "Lanthanides", "157.25", "solid", 6, null],
  Tb: [65, "Terbium", "Lanthanides", "158.93", "solid", 6, null],
  Dy: [66, "Dysprosium", "Lanthanides", "162.50", "solid", 6, null],
  Ho: [67, "Holmium", "Lanthanides", "164.93", "solid", 6, null],
  Er: [68, "Erbium", "Lanthanides", "167.26", "solid", 6, null],
  Tm: [69, "Thulium", "Lanthanides", "168.93", "solid", 6, null],
  Yb: [70, "Ytterbium", "Lanthanides", "173.05", "solid", 6, null],
  Lu: [71, "Lutetium", "Lanthanides", "174.97", "solid", 6, null],
  Hf: [72, "Hafnium", "Transition metals", "178.49", "solid", 6, 4],
  Ta: [73, "Tantalum", "Transition metals", "180.95", "solid", 6, 5],
  W: [74, "Tungsten", "Transition metals", "183.84", "solid", 6, 6],
  Re: [75, "Rhenium", "Transition metals", "186.21", "solid", 6, 7],
  Os: [76, "Osmium", "Transition metals", "190.23", "solid", 6, 8],
  Ir: [77, "Iridium", "Transition metals", "192.22", "solid", 6, 9],
  Pt: [78, "Platinum", "Transition metals", "195.08", "solid", 6, 10],
  Au: [79, "Gold", "Transition metals", "196.97", "solid", 6, 11],
  Hg: [80, "Mercury", "Transition metals", "200.59", "liquid", 6, 12],
  Tl: [81, "Thallium", "Post-transition metals", "204.38", "solid", 6, 13],
  Pb: [82, "Lead", "Post-transition metals", "207.2", "solid", 6, 14],
  Bi: [83, "Bismuth", "Post-transition metals", "208.98", "solid", 6, 15],
  Po: [84, "Polonium", "Post-transition metals", null, "solid", 6, 16],
  At: [85, "Astatine", "Halogens", null, "solid", 6, 17],
  Rn: [86, "Radon", "Noble gases", null, "gas", 6, 18],
  Fr: [87, "Francium", "Alkali metals", null, "solid", 7, 1],
  Ra: [88, "Radium", "Alkaline earth metals", null, "solid", 7, 2],
  Ac: [89, "Actinium", "Actinides", null, "solid", 7, null],
  Th: [90, "Thorium", "Actinides", "232.04", "solid", 7, null],
  Pa: [91, "Protactinium", "Actinides", "231.04", "solid", 7, null],
  U: [92, "Uranium", "Actinides", "238.03", "solid", 7, null],
  Np: [93, "Neptunium", "Actinides", null, "solid", 7, null],
  Pu: [94, "Plutonium", "Actinides", null, "solid", 7, null],
  Am: [95, "Americium", "Actinides", null, "solid", 7, null],
  Cm: [96, "Curium", "Actinides", null, "solid", 7, null],
  Bk: [97, "Berkelium", "Actinides", null, "solid", 7, null],
  Cf: [98, "Californium", "Actinides", null, "solid", 7, null],
  Es: [99, "Einsteinium", "Actinides", null, "solid", 7, null],
  Fm: [100, "Fermium", "Actinides", null, "unknown", 7, null],
  Md: [101, "Mendelevium", "Actinides", null, "unknown", 7, null],
  No: [102, "Nobelium", "Actinides", null, "unknown", 7, null],
  Lr: [103, "Lawrencium", "Actinides", null, "unknown", 7, null],
  Rf: [104, "Rutherfordium", "Transition metals", null, "unknown", 7, 4],
  Db: [105, "Dubnium", "Transition metals", null, "unknown", 7, 5],
  Sg: [106, "Seaborgium", "Transition metals", null, "unknown", 7, 6],
  Bh: [107, "Bohrium", "Transition metals", null, "unknown", 7, 7],
  Hs: [108, "Hassium", "Transition metals", null, "unknown", 7, 8],
  Mt: [109, "Meitnerium", "Transition metals", null, "unknown", 7, 9],
  Ds: [110, "Darmstadtium", "Transition metals", null, "unknown", 7, 10],
  Rg: [111, "Roentgenium", "Transition metals", null, "unknown", 7, 11],
  Cn: [112, "Copernicium", "Transition metals", null, "unknown", 7, 12],
  Nh: [113, "Nihonium", "Post-transition metals", null, "unknown", 7, 13],
  Fl: [114, "Flerovium", "Post-transition metals", null, "unknown", 7, 14],
  Mc: [115, "Moscovium", "Post-transition metals", null, "unknown", 7, 15],
  Lv: [116, "Livermorium", "Post-transition metals", null, "unknown", 7, 16],
  Ts: [117, "Tennessine", "Halogens", null, "unknown", 7, 17],
  Og: [118, "Oganesson", "Noble gases", null, "unknown", 7, 18],
};

/** Technetium, promethium and everything from polonium on have no stable isotope. */
const isRadioactive = (number) =>
  number === 43 || number === 61 || number >= 84;

/** The second line of a row: weight, radioactivity, state and place in the table. */
function details({ number, weight, state, period, group }) {
  const t = (key, params) =>
    i18n(`styleguide.sections.select.showcases.elements.${key}`, params);
  const place =
    group == null
      ? t("place_f_block", { period })
      : t("place", { period, group });
  return [
    weight == null ? null : t("weight", { weight }),
    isRadioactive(number) ? t("radioactive") : null,
    t(`states.${state}`),
    place,
  ]
    .filter(Boolean)
    .join(" · ");
}

/**
 * Matches when every word typed appears in the element's data, so "liquid", "radioactive" or
 * "gas period 2" narrow the list by a property. A number must match a whole value: "18" finds
 * group 18 and argon, not fluorine's weight of 18.998. "period 2" and "group 18" match as pairs,
 * so helium's atomic number doesn't count as period 2.
 */
function matchesElement(element, term) {
  const words = tokenize(term);
  return words.every((word) =>
    element.searchTokens.some((token) =>
      EXACT_WORD.test(word) ? token === word : token.includes(word)
    )
  );
}

/** Numbers and period/group pairs match whole tokens; other words match inside them. */
const EXACT_WORD = /^(\d|(period|group)-\d)/;

/** Lowercases text, joins "period 2" into one "period-2" token, and splits it into words. */
function tokenize(text) {
  return text
    .toLowerCase()
    .replace(/\b(period|group) (\d+)/g, "$1-$2")
    .split(/[\s,·]+/)
    .filter(Boolean);
}

/* Groups appear in the order the table first reaches them, each in atomic-number order. */
const FAMILY_ORDER = [
  ...new Set(Object.values(ELEMENTS).map(([, , family]) => family)),
];

export default class ElementsSelectExample extends Component {
  @tracked value = "Ne";

  elements = Object.entries(ELEMENTS)
    .map(([id, [number, name, family, weight, state, period, group]]) => ({
      id,
      number,
      name,
      family,
      details: details({ number, weight, state, period, group }),
    }))
    .map((element) => ({
      ...element,
      searchTokens: tokenize(
        [
          element.id,
          element.name,
          element.family,
          element.number,
          element.details,
        ].join(" ")
      ),
    }))
    .sort(
      (a, b) =>
        FAMILY_ORDER.indexOf(a.family) - FAMILY_ORDER.indexOf(b.family) ||
        a.number - b.number
    );

  groupHeader = (key) => key;

  @action
  update(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @filterBy={{matchesElement}}
      @groupBy="family"
      @groupHeader={{this.groupHeader}}
      @identifier="sg-elements"
      @onChange={{this.update}}
      @options={{this.elements}}
      @value={{this.value}}
      @variant="button"
    >
      <:selection as |option|>
        <span class="select-examples__row --glyph">
          <span aria-hidden="true" class="select-showcases__element">
            {{option.record.id}}
          </span>
          {{option.label}}
        </span>
      </:selection>

      <:option as |option|>
        <span class="select-examples__row --glyph">
          <span aria-hidden="true" class="select-showcases__element">
            {{option.record.id}}
          </span>
          <span class="select-examples__details">
            <span class="select-examples__primary">{{option.label}}</span>
            <span class="select-examples__secondary">
              {{option.record.details}}
            </span>
          </span>
          <span class="select-examples__meta">{{option.record.number}}</span>
        </span>
      </:option>
    </DSelect>
  </template>
}
