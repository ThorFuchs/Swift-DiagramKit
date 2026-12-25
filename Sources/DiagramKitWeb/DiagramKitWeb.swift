// SPDX-License-Identifier: Apache-2.0
@_exported import DiagramKit

/// Helpers for engines that run JavaScript in JavaScriptCore or WebKit.
///
/// - ``WebDOM``: a small deterministic browser surface in three layers
///   (runtime, DOM core, canvas), so browser chart libraries run in a bare
///   JavaScriptCore context. Swift-Plot runs Observable Plot on it.
/// - ``WebTextMeasurer`` and ``CSSFont``: CoreText text metrics for that DOM.
/// - ``WebNotebook``: the hand-drawn look for engines that produce SVG.
///
/// The host set-up, resource loading and error mapping that Swift-ECharts,
/// Swift-Vega-Lite, Swift-AntV, Swift-PlantUML and Swift-Mermaid each carry
/// today move here one at a time; AntV and PlantUML carry their own copies of
/// this DOM until they move.
public enum DiagramKitWeb {}
