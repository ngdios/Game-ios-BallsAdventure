import SwiftUI
import GameKit

// Android 1.1 rewards: the 7-day daily reward and the per-chapter star chest.
// Amounts and rules live in `Progress` (DAILY_REWARDS, CHEST_STARS, chestReward).

/// Daily reward dialog: seven day tiles, the streak line and CLAIM.
struct DailyRewardDialog: View {
    let visible: Bool
    let progress: Progress
    let today: Int64
    let onClaim: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let day = progress.dailyDay(today)
        // tiles 1..done are claimed; when nothing is claimable today, the streak's last day is the claimed one
        let done = day > 0 ? day - 1 : (progress.dailyStreak > 0 ? (progress.dailyStreak - 1) % 7 + 1 : 0)
        GameDialog(visible, onDismiss: onDismiss) {
            WoodPanel(title: "DAILY REWARD") {
                GameText("Come back every day for bigger rewards!", size: 16, color: Color(argb: 0xFFEAF8EE), maxLines: 2)
                Spacer().frame(height: 12)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(1...4, id: \.self) { d in DayTile(day: d, claimed: d <= done, today: d == day) }
                    }
                    HStack(spacing: 8) {
                        ForEach(5...6, id: \.self) { d in DayTile(day: d, claimed: d <= done, today: d == day) }
                        DayTile(day: 7, claimed: 7 <= done, today: day == 7, wide: true)
                    }
                }
                Spacer().frame(height: 12)
                if day > 0 {
                    let streak = progress.lastDailyDay == today - 1 ? progress.dailyStreak + 1 : 1
                    GameText("Day \(streak) in a row! Keep your streak going.", size: 15, color: GameColors.SkyPale, maxLines: 2)
                    Spacer().frame(height: 12)
                    WoodButton("CLAIM \(Progress.DAILY_REWARDS[day - 1])", onClaim, color: .GOLD, icon: .COIN).fillMaxWidth()
                } else {
                    GameText("Come back tomorrow for your next reward!", size: 15, color: GameColors.SkyPale, maxLines: 2)
                    Spacer().frame(height: 12)
                    WoodButton("OK", onDismiss, color: .GREEN).fillMaxWidth(0.75)
                }
            }
            .fillMaxWidth()
        }
    }
}

private struct DayTile: View {
    let day: Int
    let claimed: Bool
    let today: Bool
    var wide = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        let bg: Color = today ? GameColors.Gold : claimed ? GameColors.Moss : Color.black.opacity(0.28)
        VStack(spacing: 2) {
            GameText("DAY \(day)", size: 13, maxLines: 1)
            ZStack {
                GameIcon(day == 7 ? .CHEST : .COIN, size: day == 7 ? 34 : 26)
                if claimed {
                    GameIcon(.CHECK, size: 20, tint: .white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(width: 40, height: 34)
            GameText("\(Progress.DAILY_REWARDS[day - 1])", size: 15, maxLines: 1)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: wide ? .infinity : 62)
        .background(shape.fill(bg))
        .overlay(shape.strokeBorder(Color.white.opacity(today ? 0.95 : 0.3), lineWidth: today ? 3 : 2))
        .opacity(claimed && !today ? 0.75 : 1)
        .pulseScale(0.95, 1.06, period: 800, enabled: today)
    }
}

/// Star chest of one chapter: progress toward 180 stars, then OPEN.
struct StarChestDialog: View {
    let visible: Bool
    let chapter: Int
    let progress: Progress
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let stars = progress.chapterStars(chapter)
        let opened = progress.openedChests.contains(chapter)
        let ready = !opened && stars >= Progress.CHEST_STARS
        let frac = CGFloat(min(stars, Progress.CHEST_STARS)) / CGFloat(Progress.CHEST_STARS)
        GameDialog(visible, onDismiss: onDismiss) {
            WoodPanel(title: "STAR CHEST") {
                GameText("CHAPTER \(chapter + 1)", size: 18, color: GameColors.SkyPale, maxLines: 1)
                Spacer().frame(height: 8)
                GameIcon(.CHEST, size: 96).pulseScale(0.94, 1.08, period: 700, enabled: ready)
                Spacer().frame(height: 8)
                HStack(spacing: 6) {
                    GameIcon(.STAR, size: 22, tint: GameColors.Sun)
                    GameText("\(stars) / \(Progress.CHEST_STARS)", size: 20, maxLines: 1)
                }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.3))
                    Capsule().fill(GameColors.Sun).frame(width: max(0, 220 * frac))
                }
                .frame(width: 220, height: 12)
                Spacer().frame(height: 10)
                let msg = opened ? "Already opened. Finish more chapters for more chests!"
                    : ready ? "Enough stars! Open it for your reward."
                    : "Earn \(Progress.CHEST_STARS) stars in this chapter to open it."
                GameText(msg, size: 15, color: Color(argb: 0xFFEAF8EE), maxLines: 3)
                Spacer().frame(height: 14)
                if ready {
                    WoodButton("OPEN · \(Progress.chestReward(chapter))", onOpen, color: .GOLD, icon: .COIN).fillMaxWidth()
                } else {
                    WoodButton("OK", onDismiss, color: .GREEN).fillMaxWidth(0.75)
                }
            }
            .fillMaxWidth()
        }
    }
}

/// Session flag so the daily reward pops up by itself only once per launch.
@MainActor
enum DailyRewardPrompt {
    static var shown = false
}
