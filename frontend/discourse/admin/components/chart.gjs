import Component from "@glimmer/component";
import { modifier } from "ember-modifier";
import loadChartJS, {
  loadChartJSDatalabels,
} from "discourse/lib/load-chart-js";

// args:
// chartConfig - object
export default class ChartComponent extends Component {
  renderChart = modifier((element) => {
    const controller = new AbortController();
    this.#loadAndInit(element, controller.signal);
    return () => {
      controller.abort();
      this.#chart?.destroy();
      this.#chart = null;
    };
  });

  #chart;

  async #loadAndInit(element, signal) {
    const chartConfig = { ...this.args.chartConfig };

    const Chart = await loadChartJS();

    if (this.args.loadChartDataLabelsPlugin) {
      const ChartDataLabelsPlugin = await loadChartJSDatalabels();
      chartConfig.plugins = [
        ...(chartConfig.plugins || []),
        ChartDataLabelsPlugin,
      ];
    }

    if (!signal.aborted) {
      this.#chart = new Chart(element.getContext("2d"), chartConfig);
    }
  }

  <template>
    <div ...attributes>
      <div class="chart-canvas-container">
        <canvas class="chart-canvas" {{this.renderChart}}></canvas>
      </div>
    </div>
  </template>
}
