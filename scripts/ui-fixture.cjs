const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const [language = 'zh-Hans', theme = 'light', output] = process.argv.slice(2);
const dictionary = name => JSON.parse(fs.readFileSync(path.join(root, 'Resources/localizations', name + '.json'), 'utf8'));
const testTranslations = {'zh-Hans': {}, en: dictionary('en'), 'zh-Hant': dictionary('zh-Hant'), ja: dictionary('ja')};
if (!testTranslations[language]) throw Error('Unsupported test language ' + language);
const names = ({'zh-Hans': ['灵感笔记', '项目看板', '阅读清单'], 'zh-Hant': ['靈感筆記', '專案看板', '閱讀清單'], en: ['Studio Notes', 'Project Board', 'Reading List'], ja: ['アイデアノート', 'プロジェクトボード', '読書リスト']})[language];
const ids = names.map((_, i) => `com.example.demo${i + 1}`);
const icon = 'data:image/png;base64,' + fs.readFileSync(path.join(root, 'Resources/assets/nivlet-icon.png')).toString('base64');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const data = {
 ok: true, action: 'load', message: '', language, translations: testTranslations[language], testTranslations,
 general: {sleepShortcut: false, showMenu: true, appearance: theme, language, tabOrder: []}, autoLaunch: false,
 permissions: {accessibility: 'granted'},
 config: {enabled: true, shortcuts: Object.fromEntries([['left', 'LEFT'], ['right', 'RIGHT'], ['top', 'UP'], ['bottom', 'DOWN'], ['maximize', 'RETURN']].map(([id, key]) => [id, {key, mods: ['ctrl', 'alt']}]))},
 sources: [{id: 'demo.us', name: 'ABC'}, {id: 'demo.pinyin', name: language === 'en' ? 'Pinyin – Simplified' : '简体拼音'}],
 input: {enabled: true, rules: ids.map((bundleID, i) => ({bundleID, name: names[i], sourceID: i === 1 ? 'demo.pinyin' : 'demo.us'}))},
 launcher: {enabled: true, rules: ids.map((bundleID, i) => ({bundleID, name: names[i], shortcut: {key: String(i + 1), mods: ['ctrl', 'alt']}}))},
 clipboard: {config: {enabled: true, images: true, persistent: false, limit: 50, minutes: 0, excluded: []}, entries: [
  {id: 1, time: 1793325600, text: language === 'en' ? 'A little less switching. A little more focus.' : '少一点切换，多一点专注。'},
  {id: 2, time: 1793325540, text: 'https://example.com/design-notes'},
  {id: 3, time: 1793325480, text: language === 'en' ? 'Release checklist\nReview the changes · Run tests · Update documentation' : '发布清单\n审阅变更 · 运行测试 · 更新文档'}]},
 excludedAppNames: {}, appIcons: {}, applicationStates: Object.fromEntries(ids.map((id, i) => [id, {installed: true, name: names[i]}])),
 capture: {enabled: true, shortcut: {key: '4', mods: ['cmd', 'shift']}, saveDirectory: '~/Pictures/Nivlet', format: 'png', snapWindows: true, loupe: true}, capturePermission: false,
 translate: {enabled: true, selectionTrigger: 'doubleAlt', screenshotTrigger: 'doubleCtrl', mode: 'auto', remember: true, showSource: true, autoCopy: false}, translateSupported: true, translateRemembered: {ja: 'en'},
 popupShortcut: {key: 'V', mods: ['cmd', 'shift']}, popupShortcutDefault: {key: 'V', mods: ['cmd', 'shift']},
 system: Object.fromEntries(['network', 'cpu', 'memory', 'disk', 'ipv4', 'ipv6', 'date', 'lunar'].map(id => [id, true])),
 browser: {enabled: true, defaultBrowser: 'com.apple.Safari', rules: [{domain: 'example.com', browser: 'com.google.Chrome', subdomains: true}], appRules: [{bundleID: ids[0], name: names[0], browser: 'com.apple.Safari'}]},
 browserStatus: {active: true}, browsers: [{id: 'com.apple.Safari', name: 'Safari', capabilities: {clearBrowsingData: true}}, {id: 'com.google.Chrome', name: 'Google Chrome', capabilities: {clearBrowsingData: true}}],
 about: {version: read('VERSION').trim(), build: '56', icon, license: read('LICENSE'), notices: read('Resources/THIRD-PARTY-NOTICES.md')},
};
fs.writeFileSync(output, JSON.stringify(data));
