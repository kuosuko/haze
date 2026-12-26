import SwiftUI
import WidgetKit

@main
struct GuideBundle: WidgetBundle {
    var body: some Widget { GuideWidget() }
}

struct GuideWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SettingsGuide.self) { context in
            HStack(spacing: 12) {
                GuideCloud()
                GuideText(stage: context.attributes.stage(context.state))
                Spacer(minLength: 0)
                GuideSymbol(stage: context.attributes.stage(context.state)).font(.title3)
            }
            .padding(16)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color(red: 0.07, green: 0.14, blue: 0.25))
        } dynamicIsland: { context in
            let stage = context.attributes.stage(context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { GuideCloud(width: 40).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) { GuideText(stage: stage).frame(maxWidth: .infinity, alignment: .leading) }
            } compactLeading: {
                GuideCloud(width: 26)
            } compactTrailing: {
                GuideSymbol(stage: stage)
            } minimal: {
                GuideSymbol(stage: stage)
            }
        }
    }
}
