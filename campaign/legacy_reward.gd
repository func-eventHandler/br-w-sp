extends RefCounted

## Director's DecodeHard stores character codes as three substituted decimal
## digits. The first digit can use any letter of "asdfghjkl" to represent zero.
static func completed_br3(path: String) -> bool:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length() > 4000000:
		return false
	var encoded := file.get_as_text().strip_edges().to_lower()
	if encoded.length() % 3 != 0:
		return false
	var decoded := PackedByteArray()
	decoded.resize(encoded.length() / 3)
	for i in decoded.size():
		var value := 0
		for j in 3:
			var letter := encoded.substr(i*3+j,1)
			var digit := "pqwertyuio".find(letter)
			if digit == -1:
				if j != 0 or not "asdfghjkl".contains(letter):
					return false
				digit = 0
			value = value * 10 + digit
		if value > 255:
			return false
		decoded[i] = value
	var trophy := RegEx.new()
	trophy.compile("(?i)#trophies\\s*:\\s*\\[[^\\]]*#worlddomination\\s*:\\s*(?:1|true)\\s*[,\\]]")
	return trophy.search(decoded.get_string_from_ascii()) != null

