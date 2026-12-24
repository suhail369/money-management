import MoneyCore
import MoneyStorage
import WidgetKit

extension MoneyStore {
    /// Leaves the widgets their figures. A month ahead, because the days also pass while the app is closed.
    func updateWidgets() async {
        let before = changes, glances = await glances(days: 31)
        // When something was changed meanwhile, that change leads here again.
        guard before == changes, let file = GlanceFile.shared, (try? file.write(glances)) == true else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
