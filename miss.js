const fs=require('fs');
const keys=new Set();
for(const l of fs.readFileSync('Sources/en.lproj/Localizable.strings','utf8').split(/\r?\n/)){const m=l.match(/^"((?:[^"\\]|\\.)*)"\s*=/);if(m)keys.add(m[1]);}
const files=process.argv.slice(2);
const re=/(?:Text|Label|Button|navigationTitle|Section|Toggle|TextField|Picker|Stepper|DisclosureGroup|ContentUnavailableView|LabeledContent|accessibilityLabel|accessibilityHint|tr|trf|Link|Menu|SecureField|tile|line|row|driverRow|summaryTile|prompt|help)\(\s*"((?:[^"\\]|\\.)*)"/g;
for(const f of files){const s=fs.readFileSync(f,'utf8');let m;while((m=re.exec(s))){const k=m[1];if(!/[A-Za-zÁ-ú]{3}/.test(k))continue;if(k.includes('\\('))continue;if(!keys.has(k)){const ln=s.slice(0,m.index).split('\n').length;console.log(f+':'+ln+': '+k)}}}
