extends RefCounted
## Only these cosmetic fields cross the network. Numeric options have stable save IDs.
const DEFAULT := {"name":"林岚","gender":0,"hair":0,"face":0,"height":2,"build":2,"skin":1,"hair_color":0,"coat":0}
const OPTIONS := {"gender":["女","男"],"hair":["侧分短发","高马尾","齐肩直发","双丸子"],
	"face":["圆脸","鹅蛋脸","方脸"],"height":["娇小","偏矮","中等","高挑","修长"],
	"build":["纤细","清瘦","匀称","丰盈","宽厚"]}
const COLORS := {"skin":["f6d5b3","e9b48a","bd8463","895b49"],
	"hair_color":["49352e","7b4632","beb08c","344754"],"coat":["397e76","a85242","516e99","a57b37"]}

static func normalize(raw: Dictionary) -> Dictionary:
	var result := DEFAULT.duplicate()
	var text := str(raw.get("name",DEFAULT.name)).strip_edges().left(12)
	for c in ["\n","\r","\t"]:
		text = text.replace(c,"")
	result.name = text if not text.is_empty() else DEFAULT.name
	for key in DEFAULT:
		if key == "name":
			continue
		var choices: Array = OPTIONS[key] if OPTIONS.has(key) else COLORS[key]
		var value = raw.get(key,DEFAULT[key])
		if typeof(value) in [TYPE_INT,TYPE_FLOAT]:
			result[key] = clampi(int(value),0,choices.size()-1)
	return result
