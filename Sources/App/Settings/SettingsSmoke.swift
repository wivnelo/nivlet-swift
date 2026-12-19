#if DEBUG
import AppKit

extension SettingsBridge {
    func runSmoke(steps: [String]) {
        open(section: SettingsSection.generalSection.rawValue, focus: nil)
        let record = "window.__replies=[];const __receive=window.receive;window.receive=d=>{window.__replies.push({action:d.action,ok:d.ok,message:d.message,saveBatch:d.saveBatch&&{ok:d.saveBatch.ok,results:d.saveBatch.results}});return __receive(d)};"
        let report = """
        JSON.stringify({errors:window.__errors,replies:window.__replies,showMenu:document.getElementById('showMenu').checked,
        language:document.documentElement.lang,theme:document.documentElement.dataset.theme,
        version:(document.body.innerText.match(/3\\.0\\.0/)||[])[0]||null,sources:document.querySelectorAll('#inputRows select').length})
        """
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            window?.run(record)
            for (index, step) in steps.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.8) { [self] in window?.run(step) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(steps.count) * 0.8 + 1) { [self] in
                window?.run(report) { result in
                    print(result ?? "nil")
                    exit(0)
                }
            }
        }
    }
}
#endif
