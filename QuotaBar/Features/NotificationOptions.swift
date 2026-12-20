import SwiftUI

struct SnoozeControl: View {
  @Binding var until: Double
  var body: some View {
    TimelineView(.periodic(from: .now, by: 30)) { context in
      HStack {
        if until > context.date.timeIntervalSince1970 {
          Button("Resume alerts") { until = 0 }.accessibilityIdentifier("resumeAlerts")
          Text(
            "Snoozed until "
              + Date(timeIntervalSince1970: until).formatted(date: .abbreviated, time: .shortened)
          ).foregroundStyle(.secondary)
        } else {
          Button("Snooze 1 hour") {
            until = Date.now.addingTimeInterval(3600).timeIntervalSince1970
          }.accessibilityIdentifier("snoozeHour")
          Button("Snooze 24 hours") {
            until = Date.now.addingTimeInterval(86400).timeIntervalSince1970
          }
        }
      }
    }
  }
}
struct ProviderMute: View {
  let product: String
  @AppStorage var muted: Bool
  init(_ name: String) {
    product = name
    _muted = AppStorage(wrappedValue: false, "mute." + name)
  }
  var body: some View { Toggle("Mute " + product, isOn: $muted) }
}
struct NotificationOptions: View {
  let s: Store
  @AppStorage("quiet") var quiet = false
  @AppStorage("quietStart") var start = 22
  @AppStorage("quietEnd") var end = 8
  @AppStorage("snoozeUntil") var until = 0.0
  @AppStorage("dailySummary") var daily = false
  @AppStorage("weeklySummary") var weekly = false
  @AppStorage("summaryHour") var hour = 9
  @AppStorage("notificationSound") var sound = false
  @AppStorage("alertCooldown") var cooldown = 0
  var body: some View {
    SnoozeControl(until: $until)
    Toggle("Play a sound for account alerts", isOn: $sound)
    Toggle("Quiet hours", isOn: $quiet)
    if quiet {
      HStack {
        hours("From", $start)
        hours("Until", $end)
      }
      if start == end { Text("Matching hours silence alerts all day.").foregroundStyle(.orange) }
    }
    Picker("Minimum time between alerts per account", selection: $cooldown) {
      Text("Off").tag(0)
      ForEach([5, 15, 30, 60, 120], id: \.self) { Text("\($0) min").tag($0) }
    }
    Text("Exhaustion alerts bypass the cooldown. Quiet hours and snooze still apply.").font(
      .caption)
    Divider()
    Text("Usage snapshots").font(.headline)
    Toggle("Daily", isOn: $daily)
    Toggle("Weekly on Monday", isOn: $weekly)
    if daily || weekly {
      hours("Send after", $hour)
      Text("Sent while QuotaBar is running. Counts eligible sources once, including shared pools.")
        .font(.caption)
    }
    DisclosureGroup("Mute by provider") {
      ForEach(Set(s.data.accounts.map(\.product)).sorted(), id: \.self) { product in
        ProviderMute(product)
      }
    }
  }
  func hours(_ title: String, _ value: Binding<Int>) -> some View {
    Picker(title, selection: value) {
      ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
    }.frame(maxWidth: 220)
  }
}
