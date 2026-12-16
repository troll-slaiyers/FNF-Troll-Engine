package funkin.objects.cutscenes;

import funkin.objects.cutscenes.components.DialogueBoxSprite;
import funkin.objects.cutscenes.components.DialogueCharacter;
import flixel.addons.text.FlxTypeText;
import flixel.util.FlxColor;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.util.FlxTimer;
import funkin.scripts.*;
#if USING_TEXTBOX
import textbox.Settings;
import textbox.Textbox;
#end

typedef DialogueFile = {
	var dialogue:Array<DialogueLine>;
	var box_style:String;
}

typedef DialogueLine = {
	var text:String;
	var character:String;
	var character_anim:String;
	var text_speed:Int;
	var text_size:Int; // custom font size
	var line_sound:Array<String>;
	var box_animation:String;
}

// todo::: add support for scripting events within the dialogue system, smntg like how vs cord does it would be good!!!!! imppP!!!!
// also i think just Dialogue would be a better name for this
class DialogueBox extends FlxTypedGroup<FlxBasic> {
	/** Duration until the first dialogue box appears. **/
	public var introDelay:Float = 2;

	/** Duration until the dialogue box gets destroyed **/
	public var outroDelay:Float = 1;

	/** Whether the player is able to progress the dialogue. **/
	// todo: rename this, not at home rn im jus spitballing stuff i need to do
	public var canProgressDialogue:Bool = false;

	/** Variable that allows you to keep all characters on screen if needed. **/
	public var keepAllCharactersOnScreen:Bool = false;

	/** Array that will be filled with all the dialogue characters, used for preloading. **/
	var characters:Array<DialogueCharacter> = [];

	public var curLine:Int = 0;

	public var dialogueFile:DialogueFile;

	var dialogueText:Dynamic;

	// mayb rename this?
	var box:DialogueBoxSprite;

	// maybe this should be an array? or better yet ur able to specify multiple characters with a comma, i think thats better actually
	public var curCharacter:DialogueCharacter;

	var finishedLine:Bool = false;

	public var script:FunkinHScript;

	public function new(dialoguePath:String, script:String = null) {
		super();
		try {
			dialogueFile = Paths.json(dialoguePath);
			loadCutscene();
			loadScript(script);
		}
	}

	public function loadScript(scriptPath:String) {
		if (scriptPath == null)
			return;

		var file = Paths.getHScriptPath(scriptPath);
		if (file == null) {
			trace('Couldnt find script!');
			script = null;
			return;
		}
		script = FunkinHScript.fromFile(file);
		// variables
		script.set("this", this);
	}

	public function loadCutscene() {
		loadCharacters();

		box = new DialogueBoxSprite(dialogueFile.box_style);
		box.visible = false;
		add(box);

		box?.script?.call("onCreate");
		#if USING_TEXTBOX
		var settings:Settings = {
			font: Paths.font(box.font),
			fontSize: getTextSize(-1),
			textFieldWidth: box.textWidth,
			color: FlxColor.fromString(box.textColor),
			numLines: 3,
			charactersPerSecond: getTextSpeed()
		};
		dialogueText = new Textbox(box.textOffsets[0], box.textOffsets[1], settings);
		// dialogueText.setText();
		#else
		dialogueText = new FlxTypeText(box.textOffsets[0], box.textOffsets[1], box.textWidth, '', getTextSize(-1));

		dialogueText.setFormat(Paths.font(box.font), getTextSize(-1), FlxColor.fromString(box.textColor));

		dialogueText.borderSize = box.shadowWidth;
		dialogueText.completeCallback = finishLine;
		#end
		dialogueText.antialiasing = box.antialiasing;

		add(dialogueText);

		new FlxTimer().start(introDelay, function(tmr:FlxTimer) {
			canProgressDialogue = true;
			box.visible = true;
			createNewLine();
		});

		// spr attachements since the week 6 hand doesnt work rn, todo
		box?.script?.call("onCreatePost");
		script?.call("onCreatePost");

		this.cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
	}

	public function finishLine() {
		finishedLine = true;
		box.script?.call("onFinishLine");
		script?.call("onFinishLine");
	}

	// todo: mayb redo??? idk
	function loadCharacters() {
		var charactersList:Array<String> = [];

		for (dialogueLine in dialogueFile.dialogue) {
			if (dialogueLine != null && dialogueLine.character != null) {
				var newCharacter:String = dialogueLine.character;
				if (!charactersList.contains(newCharacter))
					charactersList.push(newCharacter);
			}
		}

		for (curCharacter in charactersList) {
			var char:DialogueCharacter = new DialogueCharacter(curCharacter);
			char.updateHitbox();
			char.scrollFactor.set();
			char.visible = false;
			add(char);
			characters.push(char);
		}
	}

	override function update(elapsed:Float) {
		// todo: maybe have a proper log book for dialogue.
		script?.call("onUpdate", [elapsed]);
		super.update(elapsed);
	}

	public function progress() {
		trace('trying to progress');
		if (!canProgressDialogue)
			return;
		#if USING_TEXTBOX
		if (finishedLine) {
			curLine++;
			createNewLine();
		}
		#else
		if (finishedLine) {
			curLine++;
			createNewLine();
		} else {
			skipCurLine();
		}
		#end
	}

	/**
	 * Function thats called when a line of dialogue is skipped mid sentence.
	 */
	function skipCurLine() {
		box?.script?.call("onSkipLine");
		#if !USING_TEXTBOX
		dialogueText.skip();
		#end
	}

	/**
	 * Creates a new line of dialogue.
	 */
	public function createNewLine() {
		box?.script?.call("onStartLine");
		script?.call("onStartLine");

		FlxG.sound.play(Paths.sound(box.dialoguePressedSound), 0.7);

		if (curLine >= dialogueFile.dialogue.length) {
			endDialogue(false);
			return;
		}

		finishedLine = false;
		var curDialogueLine:DialogueLine = dialogueFile.dialogue[curLine];

		box?.playAnimation(curDialogueLine.box_animation);

		var curChar:Int = 0;
		for (i in 0...characters.length) {
			if (characters[i].curChar == curDialogueLine.character) {
				curChar = i;
				break;
			}
		}

		// todo:redo this
		if (!keepAllCharactersOnScreen)
			for (character in characters) {
				character.visible = false;
				if (character == characters[curChar]) {
					characters[curChar].visible = true;
				}
			}
		curCharacter = characters[curChar];
		curCharacter.animation.play(curDialogueLine.character_anim);
		getTextSound();
		// dialogueText.size = getTextSize(curDialogueLine.text_size);
		#if USING_TEXTBOX
		dialogueText.setText(curDialogueLine.text);
		dialogueText.bring();
		#else
		// dialogueText.size = getTextSize(curDialogueLine.text_size);

		dialogueText.resetText(curDialogueLine.text);
		dialogueText.start(curDialogueLine.text_speed);
		#end
		box?.script?.call("onStartLinePost");
		script?.call("onStartLinePost");
	}

	/**
	 * Function that's only called when dialogue is ending.
	 * @param wasSkipped
	 */
	public function endDialogue(wasSkipped:Bool) {
		box?.script?.call("onDialogueFinish");
		script?.call("onDialogueFinish");

		new FlxTimer().start(outroDelay, function(tmr:FlxTimer) {
			kill();
			destroy();
		});
	}

	override function destroy() {
		if (script != null) {
			script.call("onDestroy");
			script.stop();
			script = null;
		}
		super.destroy();
	}

	/**
	 * Returns Text Size for the current line.
	 * @param _lineTextSize
	 * @return Int
	 */
	inline function getTextSize(_lineTextSize:Int):Int
		return _lineTextSize > 0 ? _lineTextSize : box.textSize;

	public function restart() {
		curLine = 0;
		createNewLine();
	}

	/**
	 * Function that retrieves text sound.
	 * If all fields are empty, will not play a sound.
	 * todo: add support for textbox sounds..... scary...
	 */
	private function getTextSound() {
		var dialogueTalkSound:Array<String> = null;
		if (dialogueFile.dialogue[curLine].line_sound != null)
			dialogueTalkSound = dialogueFile.dialogue[curLine].line_sound;
		else if (curCharacter.talkSound != null)
			dialogueTalkSound = curCharacter.talkSound;
		else if (box.dialogueTalkSound != null)
			dialogueTalkSound = box.dialogueTalkSound;

		if (dialogueTalkSound != null)
			dialogueText.sounds = [
				for (dialogueSound in dialogueTalkSound)
					FlxG.sound.load(Paths.sound(dialogueSound), 0.6)
			];
	}

	public inline function getTextSpeed():Int // return dialogueFile.dialogue[curLine].text_speed;
		return 12;
}
