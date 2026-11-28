//
//  GradientLineView.swift
//  Vitals
//
//  Created by gd182 on 7/29/26.
//

import SwiftUI

struct GradientLineView: View {
    let segments: [Segment]
    let namespace: String
    @AppStorage var lineWidth: Double
    @AppStorage var height: Double
    @AppStorage var transitionWidth: Double
    private var colors: UsageColorPreferences
    @AppStorage(PreferenceKeys.warningThreshold)
    private var warningThreshold: Double = PreferenceDefaults.warningThreshold
    @AppStorage(PreferenceKeys.criticalThreshold)
    private var criticalThreshold: Double = PreferenceDefaults.criticalThreshold
    @AppStorage(PreferenceKeys.panelCompact)
    private var compact = PreferenceDefaults.panelCompact
    @AppStorage(PreferenceKeys.chartFill)
    private var chartFill = PreferenceDefaults.chartFill
    private var palette = UsagePalette()
    
    init(segments: [Segment], namespace: String) {
        self.segments = segments
        self.namespace = namespace
        _lineWidth = AppStorage(
            wrappedValue: PreferenceDefaults.chartLineWidth,
            PreferenceKeys.chartLineWidth(namespace: namespace)
        )
        _height = AppStorage(
            wrappedValue: PreferenceDefaults.chartHeight,
            PreferenceKeys.chartHeight(namespace: namespace)
        )
        _transitionWidth = AppStorage(
            wrappedValue: PreferenceDefaults.chartTransitionWidth,
            PreferenceKeys.chartTransitionWidth(namespace: namespace)
        )
        colors = UsageColorPreferences(group: .charts, namespace: namespace)
    }

    private var sortedSegments: [Segment] {
        segments.filter { !$0.points.isEmpty }
    }

    var body: some View {
        Canvas { context, size in
            let sorted = sortedSegments
            var sourcePoints: [HistoryPoint] = []
            for point in sorted.flatMap(\.points) where sourcePoints.last?.index != point.index {
                sourcePoints.append(point)
            }


            guard sourcePoints.count > 1,
                  let indexRange = makeIndexRange(points: sourcePoints)
            else {
                return
            }

            let colorScale = UsageColorScale(warning: Float(warningThreshold), critical: Float(criticalThreshold))
            // Missing samples split both the stroke and its fill.
            for run in HistoryData.continuousRuns(in: sorted) where run.count > 1 {
                let points = makePoints(from: run, size: size, indexRange: indexRange)
                let start = points.first!.x
                let span = points.last!.x - start
                let categoryGradient = colors.mode == .accent ? Gradient(colors: [.accentColor, .accentColor])
                    : Gradient(stops: colorScale.gradientStops(
                    points: run, width: span, transitionWidth: transitionWidth
                ).map { .init(color: palette.color(for: $0.category),
                              location: (start + $0.location * span) / max(1, size.width)) })

                if chartFill { drawArea(
                    context: context,
                    points: points,
                    size: size,
                    categoryGradient: categoryGradient
                ) }

                let linePath = makePath(points: points)

                context.stroke(
                    linePath,
                    with: .linearGradient(
                        categoryGradient,
                        startPoint: CGPoint(
                            x: 0,
                            y: size.height / 2
                        ),
                        endPoint: CGPoint(
                            x: size.width,
                            y: size.height / 2
                        )
                    ),
                    style: StrokeStyle(
                        lineWidth: lineWidth,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
        }
        .frame(height: compact ? max(24, height * 0.6) : height)
    }


    private func drawArea(context: GraphicsContext, points: [CGPoint], size: CGSize, categoryGradient: Gradient) {
        let areaPath = makeAreaPath(
            points: points,
            bottomY: size.height
        )

        context.drawLayer { layer in
            // Apply the selected colors before masking the fill vertically.
            layer.fill(
                areaPath,
                with: .linearGradient(
                    categoryGradient,
                    startPoint: CGPoint(
                        x: 0,
                        y: size.height / 2
                    ),
                    endPoint: CGPoint(
                        x: size.width,
                        y: size.height / 2
                    )
                )
            )

            layer.blendMode = .destinationIn

            layer.fill(
                areaPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(
                            color: .white.opacity(0.35),
                            location: 0
                        ),
                        .init(
                            color: .white.opacity(0.10),
                            location: 0.7
                        ),
                        .init(
                            color: .clear,
                            location: 1
                        )
                    ]),
                    startPoint: CGPoint(
                        x: 0,
                        y: 0
                    ),
                    endPoint: CGPoint(
                        x: 0,
                        y: size.height
                    )
                )
            )
        }
    }


    private func makeIndexRange(points: [HistoryPoint]) -> ClosedRange<Int>? {
        guard let minIndex = points.min(by: { $0.index < $1.index })?.index,
              let maxIndex = points.max(by: { $0.index < $1.index })?.index,
              minIndex < maxIndex
        else { return nil }
        return minIndex...maxIndex
    }

    private func makePoints(from sourcePoints: [HistoryPoint], size: CGSize, indexRange: ClosedRange<Int>) -> [CGPoint] {
        let minIndex = indexRange.lowerBound
        let maxIndex = indexRange.upperBound
        let indexDistance = maxIndex - minIndex
        
        guard indexDistance > 0 else {
            return []
        }
        
        return sourcePoints.map { point in
            let normalizedX = CGFloat(point.index - minIndex) / CGFloat(indexDistance)
            
            let clampedValue = min(max(CGFloat(point.value), 0), 100)
            
            let normalizedY = clampedValue / 100
            
            return CGPoint(x: normalizedX * size.width, y: (1 - normalizedY) * size.height)
        }
    }

    private func makePath(points: [CGPoint]) -> Path {
        guard let firstPoint = points.first else {
            return Path()
        }

        var path = Path()
        path.move(to: firstPoint)

        appendSmoothCurve(to: &path,points: points)

        return path
    }

    private func makeAreaPath(points: [CGPoint], bottomY: CGFloat) -> Path {
        guard let firstPoint = points.first,
              let lastPoint = points.last
        else {
            return Path()
        }

        var path = Path()
        path.move(to: firstPoint)

        appendSmoothCurve(to: &path,points: points)

        path.addLine(to: CGPoint(x: lastPoint.x, y: bottomY))

        path.addLine(to: CGPoint(x: firstPoint.x, y: bottomY))

        path.closeSubpath()

        return path
    }

    private func appendSmoothCurve(to path: inout Path, points: [CGPoint]) {
        guard points.count > 1 else {
            return
        }

        for index in 0..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]

            let middleX = (current.x + next.x) / 2

            path.addCurve(to: next, control1: CGPoint(x: middleX, y: current.y), control2: CGPoint(x: middleX,y: next.y))
        }
    }
}
