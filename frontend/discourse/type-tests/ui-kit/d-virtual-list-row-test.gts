import DVirtualList from "discourse/ui-kit/d-virtual-list";

interface Row {
  id: number;
  label: string;
}

declare const rows: readonly Row[];
declare function estimate(row: Row, index: number): number;

const Positives = <template>
  <DVirtualList
    @as="ul"
    @estimateSize={{estimate}}
    @items={{rows}}
    @ownedRow={{true}}
    as |item row|
  >
    <li {{row.place row.start row.index}} {{row.measure}}>{{item.label}}</li>
  </DVirtualList>
</template>;

export default Positives;
