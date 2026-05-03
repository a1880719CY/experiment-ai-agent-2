extends Node2D

var processID: int
@export var ai_url:String = "http://127.0.0.1:11434/api/generate"
@export var ai_embed_url:String = "http://127.0.0.1:11434/api/embed"
@export var model_strong = {
	"name" = "Tutel:latest",
	"size" = 7.2
}
@export var model_weak = {
	"name" = "tutel2:latest",
	"size" = 1.6
}
@export var embed_model ="nomic-embed-text"
@export var classifier_model ="classifier"

@export var p_bar_speed = 1
var start_time: float

signal finished_similarity_cal(prompt_embed:PackedFloat32Array)
signal finish_chat_embed(chat_embed:Array)
signal finish_chat_class(question_type:Dictionary)
enum pet_mode{
	REPLY = 0,
	INPUT = 1,
	BUTTON_MENU = 2,
	LOADING = 3,
	MOVING = 4,
	EMBED_EVENT = 5,
	EMBED_QUESTION = 6,
	EMBED_REPLY = 7,
	EMBED_CLASS = 8
}

var body_template = {
	"model": model_strong["name"],
	"prompt": "Hello, how are you?"
}

var embed_body_template = {
	"model": embed_model,
	"input": ""
}

var classifier_body_template = {
	"model": classifier_model,
	"prompt": "",
	"stream":false
}

var new_event = {
	"day": "2",
	"month": "5",
	"year": "2026",
	"event": "go hiking with friends",
	"Unix": 0
}
var chat_history_template = {
	"day": "",
	"month": "",
	"year": "",
	"chat_id": 0,
	"user_question": "",
	"ai_reply": ""
}
var current_chat = 0
var current_question:String
var storage_event:Array = []
var storage_chat:Array = []
var curret_state:int

var loadingScreen_thread = Thread.new()

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	
	get_tree().set_auto_accept_quit(false)
	curret_state = pet_mode.BUTTON_MENU
	new_event["Unix"] = int(Time.get_unix_time_from_system())
	print(JSON.stringify(new_event))
	print(str(new_event))
	check_nvidia_free_vram()
	var output := []
	processID = OS.create_process("ollama", ["serve"])
	var exit_code = OS.execute("ollama", ["list"], output)
	if exit_code == 0:
		print(output)
		# proces bar setting
		#OS.execute("ollama", ["run "+ embed_model], output)
		send_embed_request(str(new_event), "Event")

		$HTTPRequest.request_completed.connect(_on_http_request_request_completed)
	else:
		print(exit_code)
		print("error")
	pass # Replace with function body.

func check_nvidia_free_vram() -> float:
	
	var output = []
	var exit_code1 = OS.execute(
		"nvidia-smi",
		[
			"--query-gpu=memory.used,memory.total",
			"--format=csv,noheader,nounits"
		],
		output
	)
	var used:int
	var total:int
	if exit_code1 == 0 and output.size() > 0:
		var line = output[0].strip_edges()
		var parts = line.split(",")
		used = int(parts[0])
		total = int(parts[1])
	else:
		return -1
	var result = (total - used)/1024
	print("Free VRAM (GB):", result)
	return result
	
func check_win_free_ram() -> float:
	var output = []

	var exit_code = OS.execute(
		"wmic",
		["OS", "get", "FreePhysicalMemory"],
		output
	)
	var result = 0
	if exit_code == 0 and output.size() > 0:
		var text = output[0]
		var parts = text.split("\n")
		for p in parts:
			p = p.strip_edges()
			if p.is_valid_int():
				result = int(p)
	result = result / 1024.0 / 1024.0
	print("Free RAM (GB):", result)
	return result
	
func model_switch(model_strong:Dictionary, model_weak:Dictionary)->String:
	var total_Free_Memory = check_nvidia_free_vram()
	if total_Free_Memory == -1 || total_Free_Memory + check_win_free_ram() < model_strong["size"]:
		return model_strong["name"]
	return model_strong["name"]
	
func to_gb(bytes):
	return bytes / 1024.0 / 1024.0 / 1024.0
	
# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta: float) -> void:
	if $Sprite2D/MarginContainer3.visible:
		loading_screen_process(_delta)
	if Input.is_action_just_pressed("confirm reading"):
		if $Sprite2D/MarginContainer4.visible:
			$Sprite2D/MarginContainer4.visible = false
			$Sprite2D/MarginContainer2.visible = true
	pass

#dev define function:
func kill_ollama_server() -> bool:
	if OS.execute( "taskkill ",["/F","/IM", "ollama.exe"]) == 0:
	#if OS.kill(processID) == 0:
		print("kill success")
		return true
	else:
		return false
		
func loading_screen_process(_delta: float):
	$Sprite2D/MarginContainer3/TextureProgressBar.value += ($Sprite2D/MarginContainer3/TextureProgressBar.max_value - $Sprite2D/MarginContainer3/TextureProgressBar.value) * _delta * p_bar_speed
	#if new_value > $Sprite2D/MarginContainer3/TextureProgressBar.max_value:
		#$Sprite2D/MarginContainer3/TextureProgressBar.value = 100
	#else:
		#$Sprite2D/MarginContainer3/TextureProgressBar.value = new_value
		#$Loading_screen_Timer.start()
		#print("added and start")
	pass
		
#signal connect function:	
func _notification(event):
	if event == NOTIFICATION_WM_CLOSE_REQUEST:
		print("quiting")
		kill_ollama_server()
		get_tree().quit() # default behavior

func _on_button_pressed() -> void:
	$Sprite2D/MarginContainer.visible = false
	$Sprite2D/MarginContainer2.visible = true
	pass # Replace with function body.


func _on_line_edit_text_submitted(new_text: String) -> void:
	$Sprite2D/MarginContainer2.visible = false
	$Sprite2D/MarginContainer3.visible = true		#visile control of loading screen
	current_question = new_text
	send_chained_message(new_text)
	pass # Replace with function body.

func send_chained_message(new_text: String) -> void:
	send_embed_request(new_text, "Question")
	var prompt_embed = await finished_similarity_cal
	send_classifier_request(new_text)
	var question_type = await finish_chat_class
	var context = get_top_context(prompt_embed, 5, question_type)
	var context_text = ""
	for item in context:
		context_text += "- " + item["Content"] + "\n"
	print(context_text)
	var current_time = Time.get_datetime_dict_from_system()
	var today_date:String = str(current_time.day) + "/" + str(current_time.month) + "/" + str(current_time.year)
	current_chat += 1
	body_template["prompt"] =  """

Today date:
""" + today_date + """

Current chat_id:
""" + str(current_chat) + """

Context:
""" + context_text + """

User question:
""" + new_text + """

Answer:
"""
	#body_template["model"] = model_switch(model_strong, model_weak)
	body_template["model"] = model_strong["name"]
	print("Model chosen:", body_template["model"])
	var body = JSON.stringify(body_template)
	$Sprite2D/MarginContainer2/LineEdit.clear()
	var result = $HTTPRequest.request(ai_url,[],HTTPClient.METHOD_POST, body)
	curret_state = pet_mode.REPLY
	if result != OK:
		print("Request failed in chain: ", result)
	else:
		start_time = Time.get_ticks_msec()  # start timer
		print("sending message")
		#$Loading_screen_Timer.start()
	pass
	
func send_embed_request(new_text: String, mode:String) -> void:
	start_time = Time.get_ticks_msec()  # start timer
	if mode == "Event":
		curret_state = pet_mode.EMBED_EVENT
	elif mode == "Question":
		curret_state = pet_mode.EMBED_QUESTION
	elif mode == "Reply":
		curret_state = pet_mode.EMBED_REPLY
	elif mode == "Preload":
		curret_state = pet_mode.EMBED_EVENT
	else:
		print(" embed bugged")
	embed_body_template["input"] = new_text
	var body = JSON.stringify(embed_body_template)
	$Sprite2D/MarginContainer2/LineEdit.clear()
	var result = $HTTPRequest.request(ai_embed_url,[],HTTPClient.METHOD_POST, body)
	if result != OK:
		print("Request failed in embed: ", result)
	else:
		print("sending embed message")
	pass
	
func fixed_size_chunking(document, chunk_size:int, chunk_overlap:int):
	pass
	
func _on_http_request_request_completed(result, response_code, headers, body):
	print("recieved and start doing stuff")
	if response_code == 200:
		if curret_state == pet_mode.EMBED_EVENT or curret_state == pet_mode.EMBED_QUESTION:
			if curret_state == pet_mode.EMBED_EVENT:
				new_event["Embed"] = embed_reply_request(result, response_code, headers, body)
				storage_event.append(new_event)
				#need to save file here for consistency
			elif curret_state == pet_mode.EMBED_QUESTION:
				var prompt_embed = embed_reply_request(result, response_code, headers, body)
				finished_similarity_cal.emit(prompt_embed)
					
		elif curret_state == pet_mode.EMBED_REPLY:
			var chat_embed = embed_reply_request(result, response_code, headers, body)
			finish_chat_embed.emit(chat_embed)
			pass
		elif curret_state == pet_mode.EMBED_CLASS:
			var question_type = classifier_reply_request(result, response_code, headers, body)
			finish_chat_class.emit(question_type)
			
		else:
			user_reply_request(result, response_code, headers, body)
		pass
	elif response_code == 500:
		if curret_state == pet_mode.REPLY:
			user_reply_request(result, response_code, headers, body)
		else:
			print("embed failed")
	else:
		print("recieved failed")
		print(response_code)
		print(body.get_string_from_utf8())
		
func get_top_context(Target:PackedFloat32Array, top:int, question_type:Dictionary) -> Array:
	var scoreboard: Array = []
	var target: Array = []
	var sorted_event = sort_event(question_type)
	
	if sorted_event != null:
		for index in range(sorted_event.size()):
			var simulerity:float = cosine_similarity_calculation(Target, sorted_event[index]["Embed"])
			scoreboard.append({"Content":"<Event>" + sorted_event[index]["event"] + "<Date>" + sorted_event[index]["day"] + "/" + sorted_event[index]["month"] + "/" + sorted_event[index]["year"] + "</Event>", "score":simulerity})
	for index in range(storage_chat.size()):
		var simulerity:float = cosine_similarity_calculation(Target, storage_chat[index]["Embed"])
		scoreboard.append({"Content":"<chat history> <chat_id>" + str(storage_chat[index]["chat_id"])+ "</chat_id>" + storage_chat[index]["user_question"]+ "</user>" + storage_chat[index]["ai_reply"]+ "</ai_reply> </chat history>", "score":simulerity})
		
	scoreboard.sort_custom(func(a, b):
		return a["score"] > b["score"]
	)
	print("scoreboard:")
	print(scoreboard)
	if top > scoreboard.size():
		top = scoreboard.size()
	for index in range(top):
		target.append(scoreboard[index])
	print("target:")
	print(target)
	return target

func sort_event(question_type:Dictionary):
	var is_future:bool  = false
	if question_type["type"] == "other":
		return null
	elif question_type["type"] == "event":
		var event_storage = []
		var time_start:String = question_type["time_start"]
		var time_end:String = question_type["time_end"]
		var parts_start = time_start.split("-")
		var parts_end = time_end.split("-")
		if parts_end[0] == "future":
			is_future = true
		elif parts_start[0] == "future":
			print("classfier gone wrong")
			return null
		for index in range(storage_event.size()):
			if is_date_past(int(storage_event[index]["day"]), int(storage_event[index]["month"]),int(storage_event[index]["year"]), int(parts_start[2]), int(parts_start[1]), int(parts_start[0])):
				print("great")
				if  is_future || !is_date_past(int(storage_event[index]["day"]), int(storage_event[index]["month"]),int(storage_event[index]["year"]), int(parts_end[2]), int(parts_end[1]), int(parts_end[0])):
					print("good")
					event_storage.append(storage_event[index])
		return event_storage
	print("bugged")
	return null

func user_reply_request(_result, _response_code, _headers, body):
	if _response_code == 500:
		print("System experience heavy load, use weaker llm")
		body_template["model"] = model_weak["name"]
		var resend_body = JSON.stringify(body_template)
		print("Model chosen:", body_template["model"])
		var resend_result = $HTTPRequest.request(ai_url,[],HTTPClient.METHOD_POST, resend_body)
		if resend_result != OK:
			print("Request failed in chain: ", resend_result)
		else:
			start_time = Time.get_ticks_msec()  # start timer
			print("sending message")
	elif _response_code == 200:
		$Sprite2D/MarginContainer3/TextureProgressBar.value  = $Sprite2D/MarginContainer3/TextureProgressBar.max_value
		var text = body.get_string_from_utf8()
		var lines = text.split("\n", false)
		var full_response = ""
		for line in lines:
			var json = JSON.new()
			var error = json.parse(line)
			if error == OK:
				var data_received = json.data
				if data_received.has("response"):
					full_response += str(data_received["response"])
				else:
					print("Unexpected data")
			else:
				print("JSON Parse Error: ", json.get_error_message(), " in ", line, " at line ", json.get_error_line())
				
		var end_time = Time.get_ticks_msec()
		var duration_ms = end_time - start_time
		print("user question Response time: ", duration_ms, " ms")
		var current_time = Time.get_datetime_dict_from_system()
		print("trying embed current conversation")
		var new_chat_template = chat_history_template.duplicate_deep()
		new_chat_template["day"] = current_time.day
		new_chat_template["month"] = current_time.month
		new_chat_template["year"] = current_time.year
		new_chat_template["chat_id"] = current_chat
		new_chat_template["user_question"] = "<user>" + current_question
		new_chat_template["ai_reply"] = "<ai reply>" + full_response
		send_embed_request("user_question: " + current_question + " ai reply: " + full_response , "Reply")
		new_chat_template["Embed"] = await finish_chat_embed
		storage_chat.append(new_chat_template)
		print("end current embeding")
		$Sprite2D/MarginContainer3.visible = false		#visile control of loading screen
		#$Loading_screen_Timer.stop()
		$Sprite2D/MarginContainer4/ScrollContainer/VBoxContainer/Label.text = full_response
		$Sprite2D/MarginContainer4.visible = true
		$Sprite2D/MarginContainer3/TextureProgressBar.value  = $Sprite2D/MarginContainer3/TextureProgressBar.min_value
	pass

func embed_reply_request(_result, _response_code, _headers, body) -> PackedFloat32Array:

	print("embed successfully")
	var end_time = Time.get_ticks_msec()
	
	var duration_ms = end_time - start_time
	print("embed Response time: ", duration_ms, " ms")
	var text = body.get_string_from_utf8()
	var json = JSON.parse_string(text)
	var embedding = json["embeddings"][0]
	return embedding

func classifier_reply_request(_result, _response_code, _headers, body):
	var text = body.get_string_from_utf8()
	var json = JSON.parse_string(text)
	if typeof(json) != TYPE_DICTIONARY:
		print("Invalid JSON")
		return
	var full_response := ""
	if json.has("response"):
		full_response = str(json["response"])
	print(full_response)
	var result = parse_ai_response(full_response)
	return result
	
func parse_ai_response(text: String):
	if "<other>" in text:
		return {"type": "other"}

	if "<event>" in text:
		var start = extract_tag(text, "time_start")
		var end = extract_tag(text, "time_end")

		return {
			"type": "event",
			"time_start": start,
			"time_end": end
		}

	return {"type": "bugged in extracting class"}

func extract_tag(text: String, tag: String) -> String:
	var open_tag = "<" + tag + ">"
	var close_tag = "</" + tag + ">"

	var start_idx = text.find(open_tag)
	var end_idx = text.find(close_tag)

	if start_idx == -1 or end_idx == -1:
		return ""

	start_idx += open_tag.length()

	return text.substr(start_idx, end_idx - start_idx)

func cosine_similarity_calculation(Target:PackedFloat32Array, Comparison:PackedFloat32Array)->float:
	var product:float = 0
	var magnitudeT:float = 0
	var magnitudeC:float = 0
	for index in range(Target.size()):
		product += Target[index] * Comparison[index]
		magnitudeT += Target[index]*Target[index]
		magnitudeC += Comparison[index]*Comparison[index]
	magnitudeT = sqrt(magnitudeT)
	magnitudeC = sqrt(magnitudeC)
	return product/(magnitudeT*magnitudeC)
	
func _on_loading_screen_timer_timeout() -> void:
	print("Time to add stuff up")
	#loading_screen_process()
	pass # Replace with function body.

func send_classifier_request(new_text:String):
	var body:String = ""
	body += "<user_question>" + new_text + "</user_question>"
	var current_time = Time.get_datetime_dict_from_system()
	body += "<date>" + str(current_time.year) + "-" + str(current_time.month) + "-" + str(current_time.day) + "</date>"
	body += "<chat_history>"
	for index in range(storage_chat.size() - 1, -1, -1):
		body += "<"+str(index)+">"  + storage_chat[index]["user_question"]+ "</user>" + storage_chat[index]["ai_reply"]+ "</ai_reply>" + "</"+str(index)+">"
	body += "</chat_history>"
	classifier_body_template["prompt"] = body
	var body_request = JSON.stringify(classifier_body_template)
	var result = $HTTPRequest.request(ai_url,[],HTTPClient.METHOD_POST, body_request)
	curret_state = pet_mode.EMBED_CLASS
	if result != OK:
		print("Request failed in chain: ", result)
	else:
		start_time = Time.get_ticks_msec()  # start timer
		print("sending message")
	pass

func is_date_past(current_day: int, current_month: int, current_year: int, day: int, month: int, year: int) -> bool:
	if year < current_year:
		return true
	elif year == current_year:
		if month < current_month:
			return true
		elif month == current_year:
			if day < current_day:
				return true
	return false
	
