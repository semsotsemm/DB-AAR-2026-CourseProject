import { auditActionLabels, operationSeries } from '../../catalog.js';
import { formatFieldValue, formatMoney, queryElement } from '../dom-utils.js';

function isReducedMotionEnabled() {
  return matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function getGridLineColor(themeMode) {
  return themeMode === 'dark' ? '#ffffff14' : '#12221a12';
}

function getMutedTextColor() {
  return getComputedStyle(document.body).getPropertyValue('--muted');
}

export class OperationsLineChart {
  constructor(themeManager) {
    this.themeManager = themeManager;
    this.chartInstance = null;
    this.lastRenderArgs = null;
    this.hiddenSeriesIndices = new Set();
  }

  render(labels, points, currencyUnit) {
    this.lastRenderArgs = [labels, points, currencyUnit];
    this.chartInstance?.destroy();

    const slot = queryElement('#graph');
    if (!slot) return;

    const legendButtonsHtml = operationSeries
      .map(({ label, color }, index) => (
        `<button style="--dot:${color}" data-n="${index}" aria-pressed="${!this.hiddenSeriesIndices.has(index)}">${label}</button>`
      ))
      .join('');
    slot.innerHTML = `<div class="canvas"><canvas aria-label="Суммы операций по категориям"></canvas></div><div class="legend">${legendButtonsHtml}</div>`;

    const mutedColor = getMutedTextColor();
    const datasets = operationSeries.map(({ label, color }, index) => ({
      label,
      data: points[index],
      borderColor: color,
      backgroundColor: color,
      borderWidth: 2.6,
      pointRadius: 0,
      pointHoverRadius: 4,
      pointHitRadius: 9,
      tension: 0.4,
      cubicInterpolationMode: 'monotone',
      hidden: this.hiddenSeriesIndices.has(index)
    }));

    let highlightedIndex = -1;
    const legendButtons = [...slot.querySelectorAll('button')];
    const setHighlightedSeries = (index) => {
      if (index === highlightedIndex) return;
      highlightedIndex = index;
      legendButtons.forEach((button, buttonIndex) => button.classList.toggle('hot', buttonIndex === index));
      this.chartInstance.draw();
    };

    const glowPlugin = {
      id: 'highlightSeries',
      beforeDatasetDraw(chart, { index, meta }) {
        chart.ctx.save();
        if (highlightedIndex === index) {
          chart.ctx.shadowColor = operationSeries[index].color;
          chart.ctx.shadowBlur = 14;
          const line = meta.dataset;
          const originalOptions = line.options;
          line.options = { ...originalOptions, borderWidth: 4.2 };
          line.draw(chart.ctx, chart.chartArea);
          line.options = originalOptions;
        } else if (highlightedIndex !== -1) {
          chart.ctx.globalAlpha = 0.22;
        }
      },
      afterDatasetDraw(chart) {
        chart.ctx.restore();
      }
    };

    this.chartInstance = new Chart(slot.querySelector('canvas'), {
      plugins: [glowPlugin],
      type: 'line',
      data: { labels, datasets },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: isReducedMotionEnabled() ? false : { duration: 650, easing: 'easeOutQuart' },
        interaction: { mode: 'index', intersect: false },
        plugins: {
          legend: { display: false },
          tooltip: {
            filter: (item) => highlightedIndex < 0 || item.datasetIndex === highlightedIndex,
            callbacks: {
              label: (context) => `${context.dataset.label} · ${formatMoney(context.raw)} ${currencyUnit}`
            }
          }
        },
        scales: {
          x: { grid: { display: false }, ticks: { maxTicksLimit: 7, color: mutedColor } },
          y: {
            beginAtZero: true,
            ticks: { maxTicksLimit: 5, color: mutedColor },
            grid: { color: getGridLineColor(this.themeManager.getMode()) }
          }
        },
        onHover: (event, _elements, chart) => {
          let nearestIndex = -1;
          let minDistance = 18;
          for (const meta of chart.getSortedVisibleDatasetMetas()) {
            const point = meta.dataset.interpolate({ x: event.x }, 'x');
            const gap = Math.abs(event.y - point?.y);
            if (gap < minDistance) {
              nearestIndex = meta.index;
              minDistance = gap;
            }
          }
          setHighlightedSeries(nearestIndex);
        }
      }
    });

    this.chartInstance.canvas.onmouseleave = () => setHighlightedSeries(-1);
    this.chartInstance.canvas.addEventListener('touchend', () => setHighlightedSeries(-1));

    for (const button of legendButtons) {
      const seriesIndex = Number(button.dataset.n);
      button.onmouseenter = () => {
        if (!this.hiddenSeriesIndices.has(seriesIndex)) setHighlightedSeries(seriesIndex);
      };
      button.onmouseleave = () => setHighlightedSeries(-1);
      button.onclick = () => {
        if (this.hiddenSeriesIndices.has(seriesIndex)) {
          this.hiddenSeriesIndices.delete(seriesIndex);
        } else {
          this.hiddenSeriesIndices.add(seriesIndex);
        }
        button.setAttribute('aria-pressed', !this.hiddenSeriesIndices.has(seriesIndex));
        setHighlightedSeries(-1);
        this.chartInstance.setDatasetVisibility(seriesIndex, !this.hiddenSeriesIndices.has(seriesIndex));
        this.chartInstance.update();
      };
    }
  }

  renderFromOperations(rows, currencyUnit, periodDays) {
    const bucketCount = periodDays === 7 ? 7 : 10;
    const bucketSpanMs = (periodDays * 86_400_000) / bucketCount;
    const startTimeMs = Date.now() - bucketSpanMs * bucketCount;
    const labels = Array.from({ length: bucketCount }, (_, index) =>
      new Date(startTimeMs + bucketSpanMs * (index + 1)).toLocaleDateString('ru-RU', {
        day: '2-digit',
        month: '2-digit'
      })
    );
    const points = operationSeries.map(() => Array(bucketCount).fill(0));
    const seenOperationIds = new Set();

    for (const row of rows) {
      if (seenOperationIds.has(row.OPERATION_ID)) continue;
      seenOperationIds.add(row.OPERATION_ID);

      const seriesIndex = operationSeries.findIndex(({ type }) => type === row.OPERATION_TYPE);
      const bucketIndex = Math.floor((Date.parse(row.CREATED_AT) - startTimeMs) / bucketSpanMs);
      if (seriesIndex >= 0 && bucketIndex >= 0 && bucketIndex < bucketCount && row.OPERATION_STATUS === 'COMPLETED') {
        points[seriesIndex][bucketIndex] += Number(row.AMOUNT);
      }
    }

    this.render(labels, points, currencyUnit);
  }

  redraw() {
    if (this.chartInstance && this.lastRenderArgs && document.getElementById('graph')) {
      this.render(...this.lastRenderArgs);
    }
  }
}

export class AuditLogsCharts {
  static GRAPH_TITLES = {
    DAY: 'События по дням',
    ACTION: 'Действия',
    ACTOR: 'Участники'
  };

  static PALETTE = ['#16b887', '#5193f7', '#efaf32', '#ef7499', '#fc8246', '#45c3d8', '#a1bc39', '#ec5252'];

  constructor(themeManager) {
    this.themeManager = themeManager;
    this.charts = new Map();
    this.lastLogRows = null;
  }

  render(logRows) {
    this.lastLogRows = logRows;
    if (!logRows) return;

    const mutedColor = getMutedTextColor();
    const gridColor = getGridLineColor(this.themeManager.getMode());

    for (const [kind, title] of Object.entries(AuditLogsCharts.GRAPH_TITLES)) {
      this.charts.get(kind)?.destroy();
      const panel = queryElement(`#plot-${kind}`);
      if (!panel || panel.hidden) continue;

      const rows = logRows.filter((row) => row.KIND === kind);
      const isLine = kind === 'DAY';
      const isDoughnut = kind === 'ACTOR';
      const labels = rows.map((row) =>
        isLine ? row.LABEL.slice(5).split('-').reverse().join('.') : auditActionLabels[row.LABEL] || row.LABEL
      );

      panel.innerHTML = `<h3>${title}</h3>${
        rows.some((row) => row.QTY)
          ? `<div class="canvas"><canvas aria-label="${title}"></canvas></div>`
          : '<p>Событий пока нет.</p>'
      }`;

      const canvas = panel.querySelector('canvas');
      if (!canvas) continue;

      const axisConfig = {
        ticks: { color: mutedColor, precision: 0, maxTicksLimit: 7 },
        grid: { color: gridColor }
      };

      this.charts.set(
        kind,
        new Chart(canvas, {
          type: isLine ? 'line' : isDoughnut ? 'doughnut' : 'bar',
          data: {
            labels,
            datasets: [
              {
                label: 'Событий',
                data: rows.map((row) => row.QTY),
                backgroundColor: isLine ? '#16b88724' : AuditLogsCharts.PALETTE,
                borderColor: isLine ? AuditLogsCharts.PALETTE[0] : 'transparent',
                borderWidth: isLine ? 3 : 1,
                fill: isLine,
                tension: 0.32,
                pointRadius: 2,
                pointHoverRadius: 6,
                borderRadius: isDoughnut ? 0 : 5,
                hoverOffset: 6
              }
            ]
          },
          options: {
            responsive: true,
            maintainAspectRatio: false,
            animation: isReducedMotionEnabled() ? false : { duration: 420 },
            indexAxis: isLine || isDoughnut ? 'x' : 'y',
            plugins: {
              legend: {
                display: isDoughnut,
                position: 'bottom',
                labels: { color: mutedColor, usePointStyle: true, boxWidth: 10 }
              }
            },
            scales: isDoughnut
              ? {}
              : {
                  x: isLine ? axisConfig : { ...axisConfig, beginAtZero: true },
                  y: isLine ? { ...axisConfig, beginAtZero: true } : { ticks: { color: mutedColor, autoSkip: false }, grid: { display: false } }
                }
          }
        })
      );
    }
  }

  redraw() {
    if (this.lastLogRows && queryElement('#plot-DAY')) {
      this.render(this.lastLogRows);
    }
  }

  reset() {
    this.lastLogRows = null;
    for (const chart of this.charts.values()) chart?.destroy();
    this.charts.clear();
  }
}

export class AdminStatsCharts {
  static ACCOUNT_COLORS = ['#13b68a', '#548def', '#f0b437', '#ed7495'];

  constructor(themeManager, operationsLineChart) {
    this.themeManager = themeManager;
    this.operationsLineChart = operationsLineChart;
    this.barChart = null;
    this.pieChart = null;
    this.lastStatsRows = null;
  }

  render(statsRows) {
    this.lastStatsRows = statsRows;
    if (!statsRows) return;

    this.barChart?.destroy();
    this.pieChart?.destroy();

    const dailyRows = statsRows.filter((row) => row.DAY_KEY);
    const accountTypeRows = statsRows.filter((row) => row.KIND);
    const labels = dailyRows.map((row) => row.DAY_KEY.slice(5).split('-').reverse().join('.'));

    this.operationsLineChart.render(
      labels,
      operationSeries.map(({ type }) => dailyRows.map((row) => row[type] ?? 0)),
      'BYN'
    );

    const mutedColor = getMutedTextColor();
    const gridColor = getGridLineColor(this.themeManager.getMode());
    const baseOptions = {
      responsive: true,
      maintainAspectRatio: false,
      animation: isReducedMotionEnabled() ? false : { duration: 550 },
      plugins: { legend: { display: false } }
    };

    const totalEl = queryElement('#total');
    if (totalEl) {
      const totalOperations = dailyRows.reduce((sum, row) => sum + row.QTY, 0);
      totalEl.textContent = `Выполнено за период · ${totalOperations.toLocaleString('ru-RU')}`;
    }

    const barsCanvas = queryElement('.bars canvas');
    if (barsCanvas) {
      this.barChart = new Chart(barsCanvas, {
        type: 'bar',
        data: {
          labels,
          datasets: [
            {
              label: 'Операции',
              data: dailyRows.map((row) => row.QTY),
              backgroundColor: '#548def',
              hoverBackgroundColor: '#18bb89',
              borderRadius: 5,
              maxBarThickness: 30
            }
          ]
        },
        options: {
          ...baseOptions,
          interaction: { mode: 'index', intersect: false },
          scales: {
            x: { grid: { display: false }, ticks: { color: mutedColor, maxTicksLimit: 6, maxRotation: 0 } },
            y: { beginAtZero: true, ticks: { color: mutedColor, precision: 0, maxTicksLimit: 5 }, grid: { color: gridColor } }
          }
        }
      });
    }

    const typeNames = accountTypeRows.map((row) => formatFieldValue('ACCOUNT_TYPE', row.KIND));
    const discCanvas = queryElement('.disc canvas');
    if (discCanvas) {
      this.pieChart = new Chart(discCanvas, {
        type: 'pie',
        data: {
          labels: typeNames,
          datasets: [
            {
              data: accountTypeRows.map((row) => row.QTY),
              backgroundColor: AdminStatsCharts.ACCOUNT_COLORS,
              borderColor: getComputedStyle(document.body).getPropertyValue('--card'),
              hoverOffset: 7
            }
          ]
        },
        options: { ...baseOptions, layout: { padding: 8 } }
      });
    }

    const typesContainer = queryElement('#types');
    if (typesContainer) {
      typesContainer.innerHTML = accountTypeRows
        .map((row, index) => `<button aria-pressed="true" style="--dot:${AdminStatsCharts.ACCOUNT_COLORS[index]}">${typeNames[index]} <b>${row.QTY}</b></button>`)
        .join('') || 'Нет счетов';

      typesContainer.querySelectorAll('button').forEach((button, index) => {
        button.onclick = () => {
          this.pieChart.toggleDataVisibility(index);
          button.setAttribute('aria-pressed', this.pieChart.getDataVisibility(index));
          this.pieChart.update();
        };
        button.onmouseenter = () => {
          this.pieChart.setActiveElements([{ datasetIndex: 0, index }]);
          this.pieChart.update('none');
        };
        button.onmouseleave = () => {
          this.pieChart.setActiveElements([]);
          this.pieChart.update('none');
        };
      });
    }
  }

  redraw() {
    if (this.lastStatsRows && queryElement('.bars canvas')) {
      this.render(this.lastStatsRows);
    }
  }

  reset() {
    this.lastStatsRows = null;
    this.barChart?.destroy();
    this.pieChart?.destroy();
    this.barChart = null;
    this.pieChart = null;
  }
}
