package funkin.states.editors;

import funkin.data.ChartingSong;
import funkin.objects.ui.ColorPicker;
import flixel.util.FlxStringUtil;
import funkin.Conductor;
import funkin.data.SongEventData;
import funkin.objects.shaders.ColorSwap;
import funkin.states.base.Prompt;

import funkin.data.StageData;
import funkin.data.CharacterData;
import funkin.objects.AttachedFlxText;
import funkin.objects.hud.HealthIcon;
import funkin.scripts.FunkinHScript;
import funkin.data.ChartData;
import funkin.data.Song;
import funkin.data.FNFSong;

import funkin.objects.notes.*;
import funkin.objects.ui.CustomFlxUI;
import funkin.objects.CoolMenuBG;

import funkin.util.FileUtil;
import math.CoolMath;
import math.CoolMath.floorDecimal;

import flixel.*;
import flixel.group.FlxGroup;
import flixel.group.FlxSpriteGroup;
import flixel.util.FlxGradient;
import flixel.addons.display.FlxGridOverlay;
import flixel.addons.ui.*;
import flixel.addons.ui.FlxUIDropDownMenu.FlxUIDropDownHeader;
import funkin.states.base.TransitionableState;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.tweens.*;
import flixel.ui.FlxButton;

import haxe.Json;
import haxe.io.Path;
import haxe.io.Bytes;
import flixel.system.FlxAssets.FlxSoundAsset;
import lime.media.AudioBuffer;
import lime.ui.FileDialog;
import openfl.geom.Rectangle;
import flixel.util.FlxSort;
#if DISCORD_ALLOWED
import funkin.api.Discord.DiscordClient;
#end

#if sys
import sys.FileSystem;
import openfl.media.Sound;
#end

using StringTools;
using Lambda;

typedef ChartingStateOptions = {
	var ?autosave:String;
	var showHistoryDisplay:Bool;
	var zeroIndexedBpms:Bool;
	var vortex:Bool;
	var mouseScrollingQuant:Bool;
	var playSoundBf:Bool;
	var playSoundDad:Bool;
	var playSoundEvents:Bool;
	var panHitSounds:Bool;
	var vsliceMouseMode:Bool;
	var bgColor1:FlxColor;
	var bgTexture:String;
	var bgIsCool:Bool;
	var gridColor1:FlxColor;
	var gridColor2:FlxColor;
}

/**
	A "session" contains editor values that are only relevant for the chart that is currently being edited.  
	
	For editor settings that should be saved check `ChartingStateOptions` instead.
**/
typedef ChartingStateSession = {
	var curSection:Int;
	var songPosition:Float;
	var selectedTrack:String;
	var trackVolumes:Map<String, Float>;
}

private var editor(get, never):ChartingState;
private inline function get_editor()
	return ChartingState.instance;

@:access(flixel.sound.FlxSound._sound)
@:access(openfl.media.Sound.__buffer)
@:allow(funkin.states.editors.ChartingState)
class ChartingState extends funkin.states.base.CustomFlxUIState
{
	public static var instance:ChartingState;

	public static function makeSession():ChartingStateSession return {
		selectedTrack: "None",
		trackVolumes: ["Inst" => 0.6],
		songPosition: 0.0,
		curSection: 0,
	}

	public static function getDefaultOptions():ChartingStateOptions return {
		autosave: null,
		showHistoryDisplay: true,
		zeroIndexedBpms: false,
		vortex: false,
		mouseScrollingQuant: false,
		playSoundBf: false,
		playSoundDad: false,
		playSoundEvents: false,
		panHitSounds: false,
		vsliceMouseMode: false,
		bgColor1: FlxColor.fromHSB(Std.random(64) * 5.625, 0.15, 0.15),
		bgTexture: 'menuDesat',
		bgIsCool: false,
		gridColor1: 0xffe7e6e6,
		gridColor2: 0xffd9d5d5,
	}

	public static function getSavedOptions():ChartingStateOptions {
		var defaultOptions:ChartingStateOptions = getDefaultOptions();
		var savedOptions:Dynamic = FlxG.save.data.chartingStateOptions;

		if (savedOptions == null) {
			FlxG.save.data.chartingStateOptions = defaultOptions;
			return defaultOptions;
		}

		for (fn in Reflect.fields(defaultOptions)) {
			if (!Reflect.hasField(savedOptions, fn)) {
				Reflect.setField(savedOptions, fn, Reflect.field(defaultOptions, fn));
			}
		}
		return savedOptions;
	}

	public static var GRID_SIZE:Int = 40;
	public static var GRID_HALF:Float = GRID_SIZE * 0.5;
	public static var SUS_WIDTH:Float = 8;

	////
	var _session(get, set):ChartingStateSession;
	function set__session(s:ChartingStateSession) {Reflect.setField(_song, "_chartEditor", s); return s;}
	function get__session() return Reflect.field(_song, "_chartEditor");

	public var options:ChartingStateOptions = getSavedOptions();

	var lockCurSection:Bool = false;
	var metronomeEnabled:Bool = false;

	////
	public var notetypeScripts:Map<String, FunkinHScript> = [];

	public var hudSkin(default, set):String = 'default';
	public var hudSkinScript:Null<FunkinHScript> = null;
	public var hudSkinMap:Map<String, FunkinHScript> = [];

	public function getHudSkinScript(name:String):Null<FunkinHScript> {
		if (name.length == 0 || hudSkinMap.exists(name))
			return hudSkinMap.get(name);

		var path = Paths.getHScriptPath('hudskins/$name');
		if (path == null)
			return null;
		
		var script:FunkinHScript = FunkinHScript.fromFile(path, name);
		hudSkinMap.set(name, script);
		return script;
	}
		
	public function set_hudSkin(value:String) {
		//hudSkinScript?.call("onSkinUnload");
		hudSkinScript = getHudSkinScript(value);
		hudSkin = value;
		//hudSkinScript?.call("onSkinLoad");
		return hudSkin;
	}

	var bg:CoolMenuBG;

	var UI_box:FlxUITabMenu;

	var txtGroup:FlxTypedGroup<FlxText>;
	var bpmTxt:FlxText;
	var zoomTxt:FlxText;
	var quantTxt:FlxText;

	/** Group that holds the F1 help texts **/
	var tipGroup:FlxGroup;

	var camPos:FlxObject;
	var strumLine:FlxSprite;
	var quantArrow:AttachedSprite;
	var quantArrowColorSwap:ColorSwap;
	var strumLineNotes:FlxTypedGroup<StrumNote>;

	var dummyArrow:FlxSprite;

	var noteObjCache = new haxe.ds.ObjectMap<NoteData, EditorNote>();
	/** Group used for recycling hold sprites **/
	var sustainRecycleBin = new FlxTypedGroup<FlxSprite>();

	var prevRenderedSustains:FlxTypedGroup<FlxSprite>;
	var prevRenderedNotes:FlxTypedGroup<EditorNote>;

	var curRenderedSustains:FlxTypedGroup<FlxSprite>;
	var curRenderedNotes:FlxTypedGroup<EditorNote>;
	var curRenderedNoteType:FlxTypedGroup<AttachedFlxText>;

	var nextRenderedSustains:FlxTypedGroup<FlxSprite>;
	var nextRenderedNotes:FlxTypedGroup<EditorNote>;

	var prevGridBG:FlxSprite;
	var gridBG:FlxSprite;
	var nextGridBG:FlxSprite;

	var waveformSprite:FlxSprite;
	var gridLayer:FlxTypedGroup<FlxSprite>;
	var gridGroup:FlxGroup;
	var beatSeparators:FlxTypedGroup<FlxSprite>;
	var fieldSeparators:FlxTypedGroup<FlxSprite>;

	var _song:SwagSong;

	var selectedNotes = new NoteSelection();

	var curSelectedEvent(default, set):PsychEventNote = null;
	var subEventIdx:Int = 0;

	/** HELD NOTE FROM CLICKING **/
	var heldNotesClick:Array<NoteData> = []; 
	/** HELD NOTES FROM VORTEX **/
	var heldNotesVortex:Array<NoteData> = []; 

	var oppHitsound:FlxSound;
	var plrHitsound:FlxSound;
	var hitsound:FlxSound;

	var playedSound:Array<Bool> = []; //Prevents ouchy GF sex sounds

	var inst:FlxSound = null;
	var tracks:Array<FlxSound>;
	var soundTracksMap:Map<String, FlxSound> = [];
	
	var songId:String;
	var songLength:Float = 0.0;
	var offset:Float = 0;

	var progressBG:FlxSprite;
	var progressBar:CustomFlxUISlider;

	var historyDisplay:HistoryDisplay;

	var iconDisplay:FlxTypedGroup<FlxSprite>;
	var iconBG:FlxSprite;
	var leftIcon:HealthIcon;
	var rightIcon:HealthIcon;
	var focusArrow:FlxSprite;

	var value1InputText:FlxUIInputText;
	var value2InputText:FlxUIInputText;

	/** Selected zoom index **/
	var curZoom:Int = 2;
	var zoomList:Array<Float> = [
		0.25,
		0.5,
		1,
		2,
		3,
		4,
		6,
		8,
		12,
		16,
		24
	];

	public static var curQuant = 3;
	public var quantizationMult:Float = (16 / 16);
	public var quantizations:Array<Int> = [
		4,
		8,
		12,
		16,
		20,
		24,
		32,
		48,
		64,
		96,
		192
	];

	/** Color used by the beat lines on the grid **/
	var beatColor:FlxColor = {
		var hsb = ClientPrefs.quantHSV[0];
		var hue = hsb[0] % 360;
		if (hue < 0) hue += 360;
		var sat = (1.0 + hsb[1] / 100);
		var brt = (1.0 + hsb[2] / 100);
		FlxColor.fromHSB(hue, sat, brt);
	}

	var noteTypeList:Array<String>;
	var songNoteTypeList:Array<String> = [];
	var eventStuff:Array<Array<String>>;
	var hudList:Array<String>;

	private var blockPressWhileTypingOnStepper:Array<CustomFlxUINumericStepper> = [];
	private var blockPressWhileScrolling:Array<FlxUIDropDownMenu> = [];
	private var blockScrollWhileHovering:Array<FlxUISlider> = [];
	
	public var hitsoundVolume(default, set):Float = 1.0;
	@:noCompletion function set_hitsoundVolume(val:Float){
		plrHitsound.volume = val;
		oppHitsound.volume = val;
		hitsound.volume = val;
		return hitsoundVolume = val;
	}


	public var playbackSpeed(default, set):Float = 1.0;
	@:noCompletion function set_playbackSpeed(val:Float){
		Conductor.changePitch(val);
		return playbackSpeed = val;
	}

	var doUpdateGridLayer = false;
	var doUpdateGridObjects = false;
	var doUpdateWaveform = false;
	var doUpdateNoteUI = false;

	public function new(data:SwagSong = null) {
		super();
		/* 
			TODO: Open the song select screen when entering the chart editor through the debug menu instead of a blank song
				(This means making the "New Song" option part of it)
		*/
		this._song = data ?? (PlayState.SONG ??= ChartData.makeSwagSong());
	}

	override function create()
	{
		instance = this;
		updateSongPos = false;
		
		TransitionableState.skipNextTransOut = true;
		MusicBeatState.stopMenuMusic();

		plrHitsound = new FlxSound().loadEmbedded(Paths.sound("monoHitsound"));
		plrHitsound.pan = -0.75;
		plrHitsound.exists = true;
		FlxG.sound.list.add(plrHitsound);

		oppHitsound = new FlxSound().loadEmbedded(Paths.sound("monoHitsound"));
		oppHitsound.pan = 0.75;
		oppHitsound.exists = true;
		FlxG.sound.list.add(oppHitsound);

		hitsound = new FlxSound().loadEmbedded(Paths.sound("hitsound"));
		hitsound.exists = true;
		FlxG.sound.list.add(hitsound);

		////
		camPos = new FlxObject();
		add(camPos);
		FlxG.camera.follow(camPos);

		////
		bg = new CoolMenuBG(null);
		bg.scrollFactor.set();
		reloadBG();
		add(bg);

		////
		gridGroup = new FlxGroup();
		gridLayer = new FlxTypedGroup<FlxSprite>();

		beatSeparators = new FlxTypedGroup<FlxSprite>();
		fieldSeparators = new FlxTypedGroup<FlxSprite>();

		waveformSprite = new FlxSprite();
		waveformSprite.visible = false;
		waveformSprite.active = false;

		strumLine = CoolUtil.blankSprite(0, 4);
		strumLineNotes = new FlxTypedGroup<StrumNote>();

		quantArrowColorSwap = new ColorSwap();

		quantArrow = new AttachedSprite('charteditor/chart_quant');
		quantArrow.shader = quantArrowColorSwap.shader;
		quantArrow.sprTracker = strumLine;
		quantArrow.xAdd = -32;
		quantArrow.yAdd = 8;
		quantArrow.visible = false;

		dummyArrow = CoolUtil.blankSprite(GRID_SIZE, GRID_SIZE);
		dummyArrow.visible = false;

		// adding it to the state so that the objects can get destroyed
		sustainRecycleBin = new FlxTypedGroup();
		sustainRecycleBin.exists = false;
		add(sustainRecycleBin);

		prevRenderedSustains = new FlxTypedGroup<FlxSprite>();
		prevRenderedNotes = new FlxTypedGroup();

		curRenderedSustains = new FlxTypedGroup<FlxSprite>();
		curRenderedNotes = new FlxTypedGroup();
		curRenderedNoteType = new FlxTypedGroup();

		nextRenderedSustains = new FlxTypedGroup<FlxSprite>();
		nextRenderedNotes = new FlxTypedGroup();

		selectionBoxSpr = new FlxSprite();
		selectionBoxSpr.makeGraphic(1, 1, 0xFF87BDD9);
		selectionBoxSpr.alpha = 0.4;
		selectionBoxSpr.exists = false;

		gridGroup.add(gridLayer);
		gridGroup.add(waveformSprite);
		gridGroup.add(beatSeparators);
		gridGroup.add(fieldSeparators);
		gridGroup.add(strumLine);
		gridGroup.add(strumLineNotes);
		gridGroup.add(dummyArrow);

		gridGroup.add(prevRenderedSustains);
		gridGroup.add(prevRenderedNotes);
		gridGroup.add(curRenderedSustains);
		gridGroup.add(curRenderedNotes);
		gridGroup.add(curRenderedNoteType);
		gridGroup.add(nextRenderedSustains);
		gridGroup.add(nextRenderedNotes);

		gridGroup.add(selectionBoxSpr);

		////
		txtGroup = new FlxTypedGroup<FlxText>();

		bpmTxt = new FlxText(12, 58, 0, "", 20);
		bpmTxt.setFormat(null, 18, 0xFFFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
		bpmTxt.borderSize = 2;
		bpmTxt.scrollFactor.set();
		txtGroup.add(bpmTxt);

		zoomTxt = new FlxText(10, 228, 0, 'Zoom: ${zoomList[curZoom] * 100}%', 16);
		zoomTxt.setFormat(null, 18, 0xFFFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
		zoomTxt.borderSize = 2;
		zoomTxt.scrollFactor.set();
		txtGroup.add(zoomTxt);

		quantTxt = new FlxText(10, 248, 0, "Beat Snap: null" , 16);
		quantTxt.setFormat(null, 18, 0xFFFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
		quantTxt.borderSize = 2;
		quantTxt.scrollFactor.set();
		txtGroup.add(quantTxt);

		var tipTxt:FlxText = new FlxText(12, 308,0, "F1 - Show help", 20);
		tipTxt.setFormat(null, 18, 0xFFFFFFFF, LEFT, FlxTextBorderStyle.OUTLINE, 0xFF000000);
		tipTxt.borderSize = 2;
		tipTxt.scrollFactor.set();
		txtGroup.add(tipTxt);

		////
		iconDisplay = new FlxTypedGroup<FlxSprite>();

		iconBG = FlxGradient.createGradientFlxSprite(1, 45 + 5 * 2, [0xFF535353, 0x00535353]);
		iconBG.blend = ADD;
		iconBG.scale.x = FlxG.width;
		iconBG.updateHitbox();
		iconBG.scrollFactor.set(0, 0);

		var eventIcon:FlxSprite = new FlxSprite(GRID_SIZE * 0.5 - 30 * 0.5, (55 - 30) * 0.5, Paths.image('charteditor/eventArrow'));
		eventIcon.scrollFactor.set(1, 0);
		eventIcon.setGraphicSize(30, 30);
		eventIcon.updateHitbox();
		
		leftIcon = new HealthIcon('bf');
		leftIcon.scrollFactor.set(1, 0);
		leftIcon.setGraphicSize(0, 45);
		leftIcon.updateHitbox();
		
		rightIcon = new HealthIcon('dad');
		rightIcon.scrollFactor.set(1, 0);
		rightIcon.setGraphicSize(0, 45);
		rightIcon.updateHitbox();

		focusArrow = new FlxSprite(Paths.image('optionsMenu/arrow'));
		focusArrow.scrollFactor.set(1, 0);
		focusArrow.scale.set(.6, .6);
		focusArrow.updateHitbox();
		focusArrow.flipY = true;

		iconDisplay.add(iconBG);
		iconDisplay.add(eventIcon);
		iconDisplay.add(leftIcon);
		iconDisplay.add(rightIcon);
		iconDisplay.add(focusArrow);
	
		////
		tipGroup = new FlxGroup();
		tipGroup.exists = false;
		
		var tipBG:FlxSprite = CoolUtil.blankSprite(440, FlxG.height, 0xFF000000);
		tipBG.alpha = 0.7;
		tipBG.scrollFactor.set();
		tipGroup.add(tipBG);

		final text =
			"W/S or Mouse Wheel - Change strum time
			\nA/D - Go to the previous/next section
			\nUp/Down - Change strum Time with snapping
			\nLeft/Right - Change Snap
			\nHold Shift to move 4x faster
			\nHold Control and click on an arrow to select it
			\nZ/X - Zoom in/out
			\n
			\nEnter - Play your chart
			\nQ/E - Decrease/Increase Note Sustain Length
			\nSpace - Stop/Resume song
			\nM - Change Camera Section focus
			\nR - Go to start of section
			\nTAB - Change UI Section
			\n
			\nCTRL + O - Open Song Select
			\nCTRL + Z/Y - Undo/Redo last placed notes
			\nCTRL + S - Save Chart
			\n
			\nF6 - Show action log
			\nF1 - Hide help
			\n
			\nHave fun charting!
		";

		for (i => str in text.split('\n')) {
			var tipText:FlxText = new FlxText(0, i * 13 + 45, tipBG.width, str, 16);
			tipText.setFormat(null, 14, FlxColor.WHITE, CENTER);
			tipText.setBorderStyle(OUTLINE, 0xFF000000, 2);
			tipText.scrollFactor.set();
			tipGroup.add(tipText);
		}

		////
		progressBG = FlxGradient.createGradientFlxSprite(1, GRID_SIZE, [0xFF474951, 0xFF37393F]);
		progressBG.scale.x = FlxG.width;
		progressBG.updateHitbox();
		progressBG.scrollFactor.set(0, 0);
		progressBG.y = FlxG.height - progressBG.height;

		var w = Math.floor(progressBG.width / 3);
		progressBar = new CustomFlxUISlider(
			Conductor, 
			'songPosition', 
			progressBG.x + (progressBG.width - w) / 2,
			progressBG.y,
			0.0, 
			songLength, 
			w, 
			15, 
			5, 
			FlxColor.WHITE, 
			FlxColor.BLACK	
		);
		progressBar.setVariable = false;
		progressBar.scrollStep = 0.0;
		progressBar.callback = function(perc) {
			if (!progressBar.dragging) return;
			var playing = Conductor.playing;
			if (playing) Conductor.pauseSong();
			Conductor.songPosition = Math.ffloor(perc * songLength);
			if (playing) Conductor.resumeSong();
		}

		progressBar.nameLabel.exists = false;
		progressBar.valueLabel.exists = false;

		progressBar.minLabel.text = "0:00";
		progressBar.minLabel.x -= 30;
		progressBar.minLabel.y = progressBar.body.y;

		progressBar.maxLabel.text = formatTime(songLength);
		progressBar.maxLabel.x += 30;
		progressBar.maxLabel.y = progressBar.body.y;

		progressBar.y += (progressBG.height - progressBar.height) / 2;
		progressBar.scrollFactor.set();

		////
		historyDisplay = new HistoryDisplay(0, 0, 10);
		historyDisplay.exists = false;
		
		////
		add(gridGroup);
		add(txtGroup);
		add(quantArrow);
		add(iconDisplay);
		add(historyDisplay);
		add(tipGroup);
		add(progressBG);
		add(progressBar);
		add(new TopBarOptions());

		////
		FlxG.mouse.visible = true;
		super.create();

		changeQuantization(curQuant, true);
		loadSkinStuff();
		loadEventStuff();
		loadNoteStuff();
		onChartLoaded();
	}

	function onChartLoaded() {
		if (_song == null) {
			var ss = new SongSelectState();
			ss.bgColor = FlxColor.fromRGB(0,0,0,240);
			ss.onSelectChart = function(song:Song, chartId:String) {
				Song.loadSong(song, chartId);
				_song = PlayState.SONG;
				ss.close();
				onChartLoaded();
			}
			ss.goBack = function() {
				// _song would never be null if you came from playstate
				MusicBeatState.switchState(new MasterEditorMenu());
			}
			this.persistentUpdate = false;
			openSubState(ss);
			return;
		}

		this.songId = _song.song;
		PlayState.SONG = _song;

		if (_song.notes.length == 0)
			pushSection();

		//fixEvents();	
		onLoadMetadata();

		getSongNoteTypes();

		_session ??= makeSession();

		Conductor.cleanup();
		Conductor.mapBPMChanges(_song);
		Conductor.changeBPM(_song.bpm);
		metroInterval = (60 / _song.bpm) * 1000;

		this.tracks = Conductor.tracks;
		loadTracks();

		Conductor.songPosition = _session.songPosition;
		
		curSection = _session.curSection;
		if (curSection >= _song.notes.length)
			curSection = _song.notes.length - 1;

		////
		progressBar.maxValue = songLength;
		progressBar.maxLabel.text = formatTime(songLength);

		historyDisplay.exists = options.showHistoryDisplay;

		if (UI_box != null) {
			UI_box.destroy();
			remove(UI_box);
		}

		blockPressWhileTypingOnStepper.resize(0);
		blockPressWhileScrolling.resize(0);
		blockScrollWhileHovering.resize(0);
		
		var tabs = [
			{name: "Editor", label: 'Editor'},
			{name: "Note", label: 'Note'},
			{name: "Event", label: 'Event'},
			{name: "Section", label: 'Section'},
			{name: "Song", label: 'Song'},
			{name: "Metadata", label: 'Metadata'},
		];

		UI_box = new CustomFlxUITabMenu(null, tabs, true);
		UI_box.resize(300, 400);
		UI_box.scrollFactor.set();
		add(UI_box);

		addMetadataUI();
		addSongUI();
		addSectionUI();
		addNoteUI();
		addEventsUI();
		addChartingUI();
		addPreferencesUI();
		addTracksUI();
		
		////
		hudSkin = _song.hudSkin;
		updateKeyCount(_song.keyCount);
		changeSection(curSection, false);	

		//
		var lastSelectedTrack = _session.selectedTrack;
		if (soundTracksMap.exists(lastSelectedTrack))
			selectTrack(lastSelectedTrack);
		else
			waveformTrackDropDown.selectedId = "None";

		////
		for (note in noteObjCache)
			note.destroy();
		noteObjCache.clear();

		selectedNotes.array.resize(0);
		curSelectedEvent = null;

		////
		utRay.resize(0);
		new NonAction("Open Chart");
	}

	private function onLoadMetadata() {
		_song.metadata ??= {};
		_song.metadata.songName ??= _song.song ?? songId ?? "Untitled";
		_song.metadata.artist ??= "";
		_song.metadata.charter ??= "";
		_song.metadata.modcharter ??= "";

		updateDiscordRPC();
	}

	function reloadBG(?key:String, ?cool:Bool):Bool {
		key ??= options.bgTexture;
		cool ??= options.bgIsCool;
		var graphic = Paths.image(key, null, false);
		if (graphic == null) return false;

		bg.color = options.bgColor1;
		bg.isCool = cool;

		bg.loadGraphic(graphic);
		bg.scale.x = bg.scale.y = SpriteTools.getFillScale(bg);
		bg.screenCenter();

		return true;
	}

	function updateStrumline() {		
		var fieldAmount:Int = 2;
		var totalStrums:Int = _song.keyCount * fieldAmount;

		strumLine.setGraphicSize(GRID_SIZE * (1 + totalStrums), 4);
		strumLine.updateHitbox();

		inline function setupStrum(fieldColumn:Int, posColumn:Int) {
			var strum:StrumNote = strumLineNotes.recycle();
			if (strum != null) {
				strum.column = fieldColumn;
				strum.reloadNote();
				strum.noteMod = _song.hudSkin;
				strum.revive();
			}else {
				strum = new StrumNote(0, 0, fieldColumn, null, _song.hudSkin);
				strumLineNotes.add(strum);
			}
			strum.setPosition(GRID_SIZE * (1 + posColumn), strumLine.y);
			strum.setGraphicSize(GRID_SIZE, GRID_SIZE);
			strum.updateHitbox();
			strum.ID = posColumn;
			return strum;
		}

		strumLineNotes.killMembers();
		for (i in 0...totalStrums)
			setupStrum(i % _song.keyCount, i);
		
		/*
		var eventStrum = setupStrum(-1, -1);
		if (eventStrum != null) {
			eventStrum.animation.addByPrefix('static', 'arrowSQUARE', 24, false);
			eventStrum.animation.addByPrefix('pressed', 'square press', 24, false);
			eventStrum.animation.addByPrefix('confirm', 'square confirm', 24, false);
			eventStrum.playAnim('static', true);
		}
		*/
	}

	function loadSkinStuff() {
		hudList = ['default'];

		var skinsLoaded:Map<String, Bool> = new Map();
		var directories:Array<String> = Paths.getFolders('hudskins');
		for (i in 0...directories.length) {
			var directory:String = directories[i];
			if(FileSystem.exists(directory)) {
				for (file in FileSystem.readDirectory(directory)) {
					var path = haxe.io.Path.join([directory, file]);
					if (!FileSystem.isDirectory(path) && Paths.isHScript(path)) {
						var skinToCheck:String = file.substr(0, file.length - 8);
						if(!skinsLoaded.exists(skinToCheck)) {
							hudList.push(skinToCheck);
							skinsLoaded.set(skinToCheck, true);
						}
					}
				}
			}
		}
	}

	function loadEventStuff() {
		eventStuff = SongEventData.getEventStuff();
	}

	function loadNoteStuff() {
		noteTypeList = [];
		
		for (noteType in defaultNoteTypeList)
			noteTypeList.push(noteType);

		var extensions:Array<String> = [
			#if HSCRIPT_ALLOWED
			'.hscript'
			#end
		];

		for (folderPath in Paths.getFolders('notetypes')) {
			for (fileName in Paths.readDirectory(folderPath)) {
				var fileExtension:Null<String> = null;

				for (ext in extensions) {
					if (fileName.endsWith(ext)) {
						fileExtension = ext;
						break;
					}
				}

				if (fileExtension == null)
					continue;

				var name:String = fileName.substr(0, fileName.length - fileExtension.length); // get file name
				if (noteTypeList.contains(name)) // if it already is on the list
					continue;

				noteTypeList.push(name);
			}
		}
	}

	function getSongNoteTypes(wipe:Bool = true) {
		if (wipe) songNoteTypeList.resize(0);
		for (section in _song.notes) {
			for (note in section.sectionNotes) {
				if (!songNoteTypeList.contains(note.noteType) && !noteTypeList.contains(note.noteType))
					songNoteTypeList.push(note.noteType);
			}
		}
	}

	override function startOutro(fuck){
		this.persistentUpdate = false;
		super.startOutro(fuck);
	}

	// move notes to their corresponding sections
	function fixOOBNotes() {
		var allSections:Array<SwagSection> = _song.notes;
		var allNotes:Array<NoteData> = [];
		var sectionStarts:Array<Float> = [];
		
		var bimp = Conductor.bpm;
		var beat:Float = 0;
		for (i => section in allSections) {			
			if (section.changeBPM)
				Conductor.changeBPM(section.bpm);

			while (section.sectionNotes.length > 0) {
				var note = section.sectionNotes.pop();
				note.strumTime = fuckFloatingPoints(note.strumTime);
				allNotes.push(note);
			}
			
			sectionStarts[i] = fuckFloatingPoints(Conductor.stepToMs(beat * 4));
			beat += getSectionBeats(i);
		}
		Conductor.changeBPM(bimp);
		
		allNotes.sort((a, b) -> return Std.int(b.strumTime - a.strumTime)); // descending order

		var curSection = 0;
		while (allNotes.length > 0) {
			var note:NoteData = allNotes.pop();

			for (i in curSection...sectionStarts.length) {
				if (note.strumTime >= sectionStarts[i])
					curSection = i;
				else
					break;
			}

			var section = allSections[curSection];

			section.sectionNotes.push(note); 
		}

		doUpdateGridObjects = true;
	}

	function fixEvents(){
		var rawEventsData:Array<PsychEventNote> = _song.events;
		rawEventsData.sort((a, b) -> return Std.int(a.strumTime - b.strumTime));
		var eventsData:Array<PsychEventNote> = [];
		for (event in rawEventsData)
		{
			var last = eventsData[eventsData.length - 1];
			if (last == null)
			{
				eventsData.push(event);
			}
			else
			{
				if (Math.abs(last.strumTime - event.strumTime) <= Conductor.jackLimit)
				{
					var fuck = eventsData[eventsData.length - 1];
					for (shit in event.subEventsData)
						fuck.subEventsData.push(shit);
				}
				else
				{
					eventsData.push(event);
				}
			}
		}

		_song.events = eventsData;
	}

	function showPopup(text:String, ?onAccept:Void->Void) {
		if (onAccept != null)
			openSubState(new Prompt(text, 0, onAccept));
		else
			openSubState(new Prompt(text, 0, onAccept, null, "OK", "OK"));
	}

	function showWarning(text:String, ?onAccept:Void->Void) {
		if (FlxG.keys.pressed.SHIFT) {
			if (onAccept != null) onAccept();
		}else {
			showPopup(text, onAccept);
		}
	}

	function addSongUI():Void
	{
		var editTracksButton:FlxUIButton = newFlxUIButton(10, 20, 'Edit Tracks', function() {
			UI_box.selected_tab_id = "Tracks";
		});

		////
		var stepperSpeed = newFlxUINumericStepper(10, 60, 0.1, 1, 0.1, 10, 1);
		stepperSpeed.value = _song.speed;
		stepperSpeed.name = 'song_speed';
		blockPressWhileTypingOnStepper.push(stepperSpeed);

		var stepperBPM = newFlxUINumericStepper(110, stepperSpeed.y, 1, 1, 1, 9000, 3);
		stepperBPM.value = Conductor.bpm;
		stepperBPM.name = 'song_bpm';
		blockPressWhileTypingOnStepper.push(stepperBPM);

		var stepperKeyCount = newFlxUINumericStepper(210, stepperBPM.y, 1, 4, Note.minKeyCount, Note.maxKeyCount, 0);
		stepperKeyCount.value = _song.keyCount;
		stepperKeyCount.name = 'song_keyCount';
		blockPressWhileTypingOnStepper.push(stepperKeyCount);

		////
		var characters:Array<Null<String>> = CharacterData.getAllCharacters();
		characters.sort(CoolUtil.alphabeticalSort);
		characters.insert(0, "null");
		var ddCharacters = FlxUIDropDownMenu.makeStrIdLabelArray(characters, true);
		ddCharacters[0].label = "<null>";
		characters[0] = null;

		var daY = stepperKeyCount.y + 35;

		var player1DropDown = newFlxUIDropDownMenu(10, daY, ddCharacters, function(character:String)
		{
			_song.player1 = characters[Std.parseInt(character)];
			updateHeads();
		});
		player1DropDown.selectedLabel = _song.player1;
		blockPressWhileScrolling.push(player1DropDown);

		var gfVersionDropDown = newFlxUIDropDownMenu(player1DropDown.x, player1DropDown.y + 40, ddCharacters, function(character:String)
		{
			_song.gfVersion = characters[Std.parseInt(character)];
			updateHeads();
		});
		gfVersionDropDown.selectedLabel = _song.gfVersion;
		blockPressWhileScrolling.push(gfVersionDropDown);

		var player2DropDown = newFlxUIDropDownMenu(player1DropDown.x, gfVersionDropDown.y + 40, ddCharacters, function(character:String)
		{
			_song.player2 = characters[Std.parseInt(character)];
			updateHeads();
		});
		player2DropDown.selectedLabel = _song.player2;
		blockPressWhileScrolling.push(player2DropDown);


		////
		var stages = StageData.getAllStages();
		stages.sort(CoolUtil.alphabeticalSort);
		stages.remove("empty");
		stages.insert(0, "empty");
		
		var stageDropDown = newFlxUIDropDownMenu(
			player1DropDown.x + 140, 
			player1DropDown.y, 
			FlxUIDropDownMenu.makeStrIdLabelArray(stages, true), 
			function(character:String)
			{
				_song.stage = stages[Std.parseInt(character)];
				trace('stage changed. index:$character, result:${_song.stage}');
			}
		);
		stageDropDown.selectedLabel = _song.stage;
		blockPressWhileScrolling.push(stageDropDown);

		var skinDropdown = newFlxUIDropDownMenu(
			stageDropDown.x, stageDropDown.y + 40, 
			FlxUIDropDownMenu.makeStrIdLabelArray(hudList, true), 
			function(skin:String){
				hudSkin = _song.hudSkin = hudList[Std.parseInt(skin)];
			}
		);
		skinDropdown.selectedLabel = _song.hudSkin;
		blockPressWhileScrolling.push(skinDropdown);

		var arrowSkin = _song.arrowSkin ?? '';	
		var noteSkinInputText = newFlxUIInputText(player2DropDown.x, player2DropDown.y + 40, 150, arrowSkin, 8);
		noteSkinInputText.name = 'song_arrowSkin';

		var splashSkin = _song.splashSkin ?? '';
		var noteSplashesInputText = newFlxUIInputText(noteSkinInputText.x, noteSkinInputText.y + 35, 150, splashSkin, 8);
		noteSplashesInputText.name = 'song_noteSplashes';
		
		var tab_group_song = new FlxUI(null, UI_box);
		tab_group_song.name = "Song";

		tab_group_song.add(editTracksButton);

		tab_group_song.add(stepperSpeed);
		tab_group_song.add(stepperBPM);
		tab_group_song.add(stepperKeyCount);
		tab_group_song.add(noteSkinInputText);
		tab_group_song.add(noteSplashesInputText);

		tab_group_song.add(new FlxText(editTracksButton.x, editTracksButton.y - 15, 0, Std.string(PlayState.song)));

		tab_group_song.add(new FlxText(stepperSpeed.x, stepperSpeed.y - 15, 0, 'Note Speed:'));
		tab_group_song.add(new FlxText(stepperBPM.x, stepperBPM.y - 15, 0, 'Song BPM:'));
		tab_group_song.add(new FlxText(stepperKeyCount.x, stepperKeyCount.y - 15, 0, 'Key Count:'));

		tab_group_song.add(new FlxText(skinDropdown.x, skinDropdown.y - 15, 0, 'HUD Skin:'));
		tab_group_song.add(new FlxText(player2DropDown.x, player2DropDown.y - 15, 0, 'Opponent:'));
		tab_group_song.add(new FlxText(gfVersionDropDown.x, gfVersionDropDown.y - 15, 0, 'Girlfriend:'));
		tab_group_song.add(new FlxText(player1DropDown.x, player1DropDown.y - 15, 0, 'Player:'));
		tab_group_song.add(new FlxText(stageDropDown.x, stageDropDown.y - 15, 0, 'Stage:'));
		
		tab_group_song.add(new FlxText(noteSkinInputText.x, noteSkinInputText.y - 15, 0, 'Note Texture:'));
		tab_group_song.add(new FlxText(noteSplashesInputText.x, noteSplashesInputText.y - 15, 0, 'Note Splashes Texture:'));
		
		tab_group_song.add(skinDropdown);
		tab_group_song.add(player2DropDown);
		tab_group_song.add(gfVersionDropDown);
		tab_group_song.add(player1DropDown);
		tab_group_song.add(stageDropDown);

		UI_box.addGroup(tab_group_song);
	}

	var stepperBeats:CustomFlxUINumericStepper;
	var check_mustHitSection:FlxUICheckBox;
	var check_gfSection:FlxUICheckBox;
	var check_changeBPM:FlxUICheckBox;
	var stepperSectionBPM:CustomFlxUINumericStepper;
	var check_altAnim:FlxUICheckBox;

	var lastSectionLabel:FlxText;
	var stepperCopy:CustomFlxUINumericStepper;

	var sectionToCopy:Int = -1;

	inline function updateLastSectionLabel()
		lastSectionLabel.text = '(Section ${curSection - stepperCopy.value})';

	inline function getEventsInRange(startTime:Float, endTime:Float):Array<PsychEventNote> {
		return _song.events.filter(function(event:PsychEventNote) {
			var strumTime:Float = fuckFloatingPoints(event.strumTime);
			return startTime <= strumTime && strumTime < endTime;
		});
	}

	function clearSection(sectionIndex:Int, clearNotes:Bool = true, clearEvents:Bool = true) {
		if (sectionIndex < 0)
			return;

		if (clearNotes) {
			_song.notes[sectionIndex].sectionNotes.resize(0);
			doUpdateNoteUI = true;
		}

		if (clearEvents) {
			var sectionStart:Float = getSectionStartTime(sectionIndex);
			var sectionEnd:Float = getSectionStartTime(sectionIndex + 1);
			var sectionEvents = getEventsInRange(sectionStart, sectionEnd);
			
			for (event in sectionEvents) {
				if (event == curSelectedEvent) {
					curSelectedEvent = null;
					changeEventSelected();
				}
				_song.events.remove(event);
			}
		}
		doUpdateGridObjects = true;
	}

	function copySection(destIdx:Int, copyIdx:Int, copyNotes:Bool = true, copyEvents:Bool = true) {
		if (copyIdx < 0)
			return;

		////
		var sectionStart:Float = getSectionStartTime(copyIdx);
		var addToTime:Float = getSectionStartTime(curSection) - sectionStart;

		////
		if (copyNotes) {
			for (note in _song.notes[copyIdx].sectionNotes) {
				var copiedNote:NoteData = note.clone();
				copiedNote.strumTime += addToTime;
				_song.notes[destIdx].sectionNotes.push(copiedNote);
			}
		}

		////
		if (copyEvents) {
			var sectionEnd:Float = getSectionStartTime(copyIdx + 1);
			var sectionEvents = getEventsInRange(sectionStart, sectionEnd);

			for (event in sectionEvents) {
				var copiedEvent:PsychEventNote = event.clone();
				copiedEvent.strumTime = fuckFloatingPoints(event.strumTime) + addToTime;
				_song.events.push(copiedEvent);
			}
			//fixEvents();
		}

		// the user can't copy to a section that isn't the current one but why not check anyway
		if (Math.abs(curSection - destIdx) <= 1)
			doUpdateGridObjects = true;
	}

	function snapSelectedNotes() {
		if (selectedNotes.length == 0)
			return;

		var actions:Array<ChartingAction> = [for (note in selectedNotes) {
			var ogTime:Float = note.strumTime;
			new DynamicAction(
				function() {
					note.strumTime = snapTime(ogTime, Conductor.stepCrochet * quantizationMult);
				},
				function() {
					note.strumTime = ogTime;
				},
				"Snap Note Position"
			);
		}];

		//// TODO: start caching note objects instead of constantly recreating them when switching sections/doing changes :/
		var f = () -> doUpdateGridObjects = true;
		actions.push(new DynamicAction(f, f));

		new GroupAction('Snap Note Positions', actions);
	}

	function swapNoteSides(notes:Array<ChartObject>) {
		var shitToDo:Array<ChartingAction> = [];

		for (note in notes) {
			if (!NoteData.isNoteData(note))
				continue;
			var note:NoteData = cast note;

			var ogCol = note.column;
			var nuCol = (note.column + _song.keyCount) % (_song.keyCount * 2);
			function set_column(v) note.column = v;
			shitToDo.push(new DynamicAction(set_column.bind(nuCol), set_column.bind(ogCol)));
		}

		if (shitToDo.length > 0) {
			final f = () -> doUpdateGridObjects = true;
			shitToDo.push(new DynamicAction(f, f));
			new GroupAction("Swap Note Sides", shitToDo);
		}
	}

	function duetNotes(toCopy:Array<ChartObject>) {
		if (toCopy.length == 0)
			return;

		//var copiedNotes:Array<NoteData> = [for (note in toCopy) note.clone()];
		var copiedNotes:Array<NoteData> = [for (note in toCopy) if (NoteData.isNoteData(note)) (cast note:NoteData).clone()];
		
		for (note in copiedNotes) {
			if (Math.floor(note.column / _song.keyCount) % 2 == 1)
				note.column -= _song.keyCount;
			else
				note.column += _song.keyCount;
		}
		
		function redo() {
			for (note in copiedNotes)
				_song.notes[curSection].sectionNotes.push(note);
			doUpdateGridObjects = true;
		}
		
		function undo() {
			for (note in copiedNotes)
				_song.notes[curSection].sectionNotes.remove(note);
			doUpdateGridObjects = true;
		}

		new DynamicAction(redo, undo, "Duet Section Notes");
	}

	function _mirrorNote(note:NoteData) {
		var keyCount = _song.keyCount;
		var fieldIndex:Int = Math.floor(note.column / keyCount);
		var column:Int = note.column % keyCount;

		note.column = (keyCount - 1 - column);
		note.column += fieldIndex * _song.keyCount;
	}

	function mirrorNotes(notes:Array<ChartObject>) {
		var shitToDo:Array<ChartingAction> = [];
		for (note in notes) {
			if (!NoteData.isNoteData(note))
				continue;

			var note:NoteData = cast note;
			var f = _mirrorNote.bind(note);
			shitToDo.push(new DynamicAction(f, f));
		}

		if (shitToDo.length > 0) {
			var f = () -> doUpdateGridObjects = true;
			shitToDo.push(new DynamicAction(f, f));
			new GroupAction("Mirror Section Notes", shitToDo);
		}
	}

	function section_swapSides() {
		swapNoteSides(_song.notes[curSection].sectionNotes);
	}	
	function section_duetNotes() {
		duetNotes(_song.notes[curSection].sectionNotes);
	}
	function section_mirrorNotes() {
		mirrorNotes(_song.notes[curSection].sectionNotes);
	}

	function addSectionUI():Void
	{
		var tab_group_section = new FlxUI(null, UI_box);
		tab_group_section.name = 'Section';

		////
		check_mustHitSection = new FlxUICheckBox(10, 15, null, null, "Must hit section", 100);
		check_mustHitSection.name = 'check_mustHit';

		check_gfSection = new FlxUICheckBox(10, check_mustHitSection.y + 30, null, null, "GF section", 100);
		check_gfSection.name = 'check_gf';

		check_altAnim = new FlxUICheckBox(10, check_gfSection.y + 30, null, null, "Alt Animation", 100);
		check_altAnim.name = 'check_altAnim';

		stepperBeats = newFlxUINumericStepper(150, 25, 1, 1, 1, 9000, 3);
		stepperBeats.name = 'section_beats';
		blockPressWhileTypingOnStepper.push(stepperBeats);

		check_changeBPM = new FlxUICheckBox(150, stepperBeats.y + 30, null, null, 'Change BPM', 100);
		check_changeBPM.name = 'check_changeBPM';

		stepperSectionBPM = newFlxUINumericStepper(150, check_changeBPM.y + 20, 1, Conductor.bpm, 0, 999, 1);
		stepperSectionBPM.name = 'section_bpm';
		blockPressWhileTypingOnStepper.push(stepperSectionBPM);

		////
		var y:Float = check_altAnim.y + 20;

		y += 15;

		var sep = CoolUtil.blankSprite(280, 2, 0xFF000000);
		sep.alpha = 0.25;
		sep.setPosition(10, y - Math.floor(sep.height / 2));
		tab_group_section.add(sep);

		y += 15;

		////
		var check_notesSec = new FlxUICheckBox(10, y, null, null, "Notes", 100);
		check_notesSec.checked = true;

		var check_eventsSec = new FlxUICheckBox(10, y + 30, null, null, "Events", 100);
		check_eventsSec.checked = true;

		//
		var x:Float = check_notesSec.x + 100;

		var copyButton = newFlxUIButton(x, y, "Select current", () -> sectionToCopy = curSection);

		var pasteButton = newFlxUIButton(x, y + 30, "Paste selected", () -> copySection(curSection, sectionToCopy, check_notesSec.checked, check_eventsSec.checked));
		pasteButton.color = FlxColor.ORANGE;
		pasteButton.label.color = FlxColor.WHITE;

		var clearSectionButton = newFlxUIButton(x, y + 60, "Clear current", () -> clearSection(curSection, check_notesSec.checked, check_eventsSec.checked));
		clearSectionButton.color = FlxColor.RED;
		clearSectionButton.label.color = FlxColor.WHITE;

		//
		var x:Float = x + 100 + 20;

		var copyLastButton:FlxUIButton = null;

		copyLastButton = newFlxUIButton(x, y, "Copy last Section", function() {
			var value:Int = Std.int(stepperCopy.value);
			if (value == 0) return;

			var copyIdx:Int = curSection - value;
			if (copyIdx < 0) return;

			////
			copySection(curSection, copyIdx, check_notesSec.checked, check_eventsSec.checked);
		});
		copyLastButton.resize(60, 30);
		
		stepperCopy = newFlxUINumericStepper(x, y + 40, 1, 1, -999, 999, 0);
		stepperCopy.callback = (_, _) -> updateLastSectionLabel();
		blockPressWhileTypingOnStepper.push(stepperCopy);
		
		lastSectionLabel = new FlxText(stepperCopy.x, stepperCopy.y + stepperCopy.height + 5, 0);
		updateLastSectionLabel();

		////
		var y:Float = clearSectionButton.y + 20;

		y += 15;

		var sep = CoolUtil.blankSprite(280, 2, 0xFF000000);
		sep.alpha = 0.25;
		sep.setPosition(10, y - Math.floor(sep.height / 2));
		tab_group_section.add(sep);

		y += 15;

		////
		var swapSection = newFlxUIButton(10, y, "Swap sides", section_swapSides);

		var duetButton = newFlxUIButton(swapSection.x + 100, y, "Duet Notes", section_duetNotes);

		var mirrorButton = newFlxUIButton(duetButton.x + 100, y, "Mirror Notes", section_mirrorNotes);

		////
		tooltips.add(check_notesSec.button, simpleTip("Whether notes should be affected when copying/clearing sections"));
		tooltips.add(check_eventsSec.button, simpleTip("Whether events should be affected when copying/clearing sections"));
		
		tooltips.add(copyButton, simpleTip("Select the current section to be copied"));
		tooltips.add(pasteButton, simpleTip("Copy the selected section's notes and events to the current section"));
		tooltips.add(clearSectionButton, simpleTip("Clear the current section's notes and events"));

		tooltips.add(swapSection, simpleTip("Swaps the notes in the current section between the player and opponent fields"));
		tooltips.add(duetButton, simpleTip("Copies the notes in the current section and pastes them on the opposite fields"));
		tooltips.add(mirrorButton, simpleTip("Mirrors the notes in the current section for each field horizontally"));

		////
		tab_group_section.add(new FlxText(stepperBeats.x, stepperBeats.y - 15, 0, 'Beats per Section:'));
		tab_group_section.add(stepperBeats);
		tab_group_section.add(stepperSectionBPM);
		tab_group_section.add(check_mustHitSection);
		tab_group_section.add(check_gfSection);
		tab_group_section.add(check_altAnim);
		tab_group_section.add(check_changeBPM);
		tab_group_section.add(copyButton);
		tab_group_section.add(pasteButton);
		tab_group_section.add(clearSectionButton);
		tab_group_section.add(check_notesSec);
		tab_group_section.add(check_eventsSec);
		tab_group_section.add(lastSectionLabel);
		tab_group_section.add(stepperCopy);
		tab_group_section.add(copyLastButton);
		tab_group_section.add(swapSection);
		tab_group_section.add(duetButton);
		tab_group_section.add(mirrorButton);

		UI_box.addGroup(tab_group_section);
	}

	var labelSelectedNotes:FlxText;
	var labelSusLength:FlxText;
	var labelStrumTime:FlxText;
	var stepperSusLength:CustomFlxUINumericStepper;
	var stepperStrumTime:CustomFlxUINumericStepper;
	var noteTypeDropDown:FlxUIDropDownMenu;
	var noteTypeInput:FlxUIInputText;
	var currentNoteType:String = '';

	function addNoteUI():Void
	{
		var tab_group_note = new FlxUI(null, UI_box);
		tab_group_note.name = 'Note';

		final DECIMALS:Int = 4;

		labelSelectedNotes = new FlxText(10, 10, 0, "No notes selected");

		stepperSusLength = newFlxUINumericStepper(10, labelSelectedNotes.y + 35, 1, 0, 0, Math.POSITIVE_INFINITY, DECIMALS, 1, newFlxUIInputText(0, 0, 120));
		stepperSusLength.name = 'note_susLength';
		blockPressWhileTypingOnStepper.push(stepperSusLength);

		stepperStrumTime = newFlxUINumericStepper(10, stepperSusLength.y + 40, 1, 0, 0, Math.POSITIVE_INFINITY, DECIMALS, 1, newFlxUIInputText(0, 0, 120));
		stepperStrumTime.name = 'note_strumTime';
		blockPressWhileTypingOnStepper.push(stepperStrumTime);

		var noteTypeSnlArray = FlxUIDropDownMenu.makeStrIdLabelArray(noteTypeList, true);

		for (i in 1...noteTypeSnlArray.length) {
			var snl = noteTypeSnlArray[i];
			snl.label = '$i. ${snl.label}';
		}

		for (noteType in songNoteTypeList) {
			var snl = new StrNameLabel(noteType, noteType);
			noteTypeSnlArray.push(snl); 
		}

		noteTypeDropDown = newFlxUIDropDownMenu(10, stepperStrumTime.y + 40, noteTypeSnlArray, function(character:String)
		{
			var typeIdx = Std.parseInt(character);
			currentNoteType = noteTypeList[typeIdx];
			new GroupAction('Change Note Type to $currentNoteType', [
				for (note in selectedNotes)
					new ChangeNoteTypeAction(note, currentNoteType)
			]);
			if (typeIdx == 0) {
				noteTypeInput.text = '';
				noteTypeInput.exists = true;
				noteTypeInput.hasFocus = true;
			}
		});
		blockPressWhileScrolling.push(noteTypeDropDown);

		noteTypeInput = newFlxUIInputText(
			noteTypeDropDown.header.text.x, noteTypeDropDown.header.text.y, 
			Math.floor(noteTypeDropDown.header.text.fieldWidth), 
			noteTypeDropDown.header.text.text,
			noteTypeDropDown.header.text.size,
			FlxColor.BLACK,
			FlxColor.TRANSPARENT,
		);

		noteTypeInput.x -= noteTypeDropDown.x;
		noteTypeInput.y -= noteTypeDropDown.y;
		noteTypeDropDown.add(noteTypeInput);

		noteTypeInput.exists = false;

		function onEnterNoteType(noteType:String) {
			noteTypeDropDown.header.text.text = noteType;
			noteTypeInput.exists = false;

			if (!noteTypeList.contains(noteType) && !songNoteTypeList.contains(noteType)) {
				songNoteTypeList.push(noteType);

				var snl = new StrNameLabel(noteType, noteType);
				noteTypeSnlArray.push(snl);

				noteTypeDropDown.setData(noteTypeSnlArray);
			}

			currentNoteType = noteType;

			new GroupAction('Change Note Type to $currentNoteType', [
				for (note in selectedNotes)
					new ChangeNoteTypeAction(note, currentNoteType)
			]);
		}
		noteTypeInput.callback = (input:String, action:String) -> {
			if (action == FlxInputText.ENTER_ACTION)
				onEnterNoteType(input);
		}
		noteTypeInput.focusLost = () -> onEnterNoteType(noteTypeInput.text);

		////
		var buttX = stepperSusLength.x + stepperSusLength.width + 24;
		var buttY = stepperSusLength.y;
		var buttYD = 40;

		var swapSidesButton = newFlxUIButton(buttX, buttY, "Swap sides", () -> swapNoteSides(selectedNotes));
		var duetButton = newFlxUIButton(buttX, buttY + buttYD, "Duet Notes", () -> duetNotes(selectedNotes));
		var mirrorButton = newFlxUIButton(buttX, buttY + buttYD * 2, "Mirror Notes", () -> mirrorNotes(selectedNotes));

		////
		tab_group_note.add(labelSelectedNotes);
		tab_group_note.add(labelSusLength = new FlxText(10, stepperSusLength.y - 15, 0, 'Sustain length:'));
		tab_group_note.add(stepperSusLength);
		tab_group_note.add(labelStrumTime = new FlxText(10, stepperStrumTime.y - 15, 0, 'Strum time:'));
		tab_group_note.add(stepperStrumTime);
		tab_group_note.add(new FlxText(10, noteTypeDropDown.y - 15, 0, 'Note type:'));
		tab_group_note.add(noteTypeDropDown);
		tab_group_note.add(swapSidesButton);
		tab_group_note.add(duetButton);
		tab_group_note.add(mirrorButton);

		UI_box.addGroup(tab_group_note);
	}

	var eventLabelStrumTime:FlxText;
	var eventStepperStrumTime:CustomFlxUINumericStepper;
	var eventDropDown:FlxUIDropDownMenu;
	var eventNameInput:FlxUIInputText;
	var eventDescText:FlxText;
	var selectedEventText:FlxText;

	function setSelectedEventType(typeName:String)
	{
		if (curSelectedEvent != null) {
			curSelectedEvent.subEventsData[subEventIdx][0] = typeName;

			doUpdateGridObjects = true;
		}
	}

	// New event buttons
	function addNewSubEvent() {
		if (curSelectedEvent == null)
			return;

		new AddNewSubEventAction(curSelectedEvent);
	}

	function removeSubEvent() {
		if (curSelectedEvent == null)
			return;

		new RemoveSubEventAction(curSelectedEvent, subEventIdx);
	}

	function subEventLeft() {
		if (curSelectedEvent == null)
			return;

		if (FlxG.keys.pressed.SHIFT) {
			new MoveSubEventAction(curSelectedEvent, subEventIdx, -1);
			return;
		}
		
		changeEventSelected(-1);		
	}

	function subEventRight() {
		if (curSelectedEvent == null)
			return;

		if (FlxG.keys.pressed.SHIFT) {
			new MoveSubEventAction(curSelectedEvent, subEventIdx, 1);
			return;
		}
		
		changeEventSelected(1);
	}

	function changeEventSelected(value:Int = 0, isAbs:Bool = false)
	{
		if (curSelectedEvent != null) {
			subEventIdx = isAbs ? value : subEventIdx + value;
			if(subEventIdx < 0) subEventIdx = Std.int(curSelectedEvent.subEventsData.length) - 1;
			else if(subEventIdx >= curSelectedEvent.subEventsData.length) subEventIdx = 0;
		}else {
			subEventIdx = 0;
		}
		updateEventsUI();
	}

	function subEventSeparate() {
		if (curSelectedEvent == null)
			return;

		if (curSelectedEvent.subEventsData.length <= 1)
			return;

		new SeparateSubEventAction(curSelectedEvent, subEventIdx);
	}

	function addEventsUI():Void
	{
		var tab_group_event = new FlxUI(null, UI_box);
		tab_group_event.name = 'Event';

		final DECIMALS:Int = 4;

		eventStepperStrumTime = newFlxUINumericStepper(10, 25, 1, 0, 0, Math.POSITIVE_INFINITY, DECIMALS, 1, newFlxUIInputText(0, 0, 120));
		eventStepperStrumTime.name = 'eventNote_strumTime';
		blockPressWhileTypingOnStepper.push(eventStepperStrumTime);

		var separateButton = newFlxUIButton(eventStepperStrumTime.x + eventStepperStrumTime.width + 10, eventStepperStrumTime.y, "Separate", subEventSeparate, false);
		separateButton.name = 'eventNote_separateSub';
		separateButton.color = FlxColor.ORANGE;
		separateButton.label.color = FlxColor.WHITE;
		separateButton.resize(0, eventStepperStrumTime.height);

		eventDescText = new FlxText(10, 200, 0, "");

		var leEvents:Array<String> = [""];
		for (i in 0...eventStuff.length)
			leEvents.push(eventStuff[i][0]);

		eventDropDown = newFlxUIDropDownMenu(
			10, 80, 
			FlxUIDropDownMenu.makeStrIdLabelArray(leEvents, true), 
			function(pressed:String) {
				var idx:Int = Std.parseInt(pressed);
				
				if (idx > 0){
					var data = eventStuff[idx-1];
					if (data != null){
						setSelectedEventType(data[0]);
						eventNameInput.text = data[0];
						eventDescText.text = data[1];
					}
				}else{
					eventDescText.text = "Type a custom event!";
					eventNameInput.text = "";
					eventNameInput.exists = true;
					eventNameInput.hasFocus = true;
				}
			}
		);
		blockPressWhileScrolling.push(eventDropDown);

		eventNameInput = newFlxUIInputText(
			eventDropDown.header.text.x, eventDropDown.header.text.y, 
			Math.floor(eventDropDown.header.text.fieldWidth), 
			eventDropDown.header.text.text,
			eventDropDown.header.text.size,
			FlxColor.BLACK,
			FlxColor.TRANSPARENT,
		);

		eventNameInput.x -= eventDropDown.x;
		eventNameInput.y -= eventDropDown.y;
		eventDropDown.add(eventNameInput);

		eventNameInput.exists = false;

		function onEnterEventName(eventName:String) {
			setSelectedEventType(eventName);
			eventDropDown.header.text.text = eventName;
			eventDescText.text = "";
			eventNameInput.exists = false;
		}
		eventNameInput.callback = (input:String, action:String) -> {
			if (action == FlxInputText.ENTER_ACTION)
				onEnterEventName(input);
		}
		eventNameInput.focusLost = () -> onEnterEventName(eventNameInput.text);

		value1InputText = newFlxUIInputText(10, 125, 116, "");
		value1InputText.name = 'event_value1';

		value2InputText = newFlxUIInputText(10, 165, 116, "");
		value2InputText.name = 'event_value2';

		////
		var removeButton = newFlxUIButton(eventDropDown.x + eventDropDown.width + 20, eventDropDown.y, '-', removeSubEvent, false);
		removeButton.name = 'event_removeSub';
		removeButton.color = FlxColor.RED;
		removeButton.label.color = FlxColor.WHITE;
		removeButton.resize(20, 20);
		
		var addButton = newFlxUIButton(removeButton.x + removeButton.width + 10, removeButton.y, '+', addNewSubEvent, false);
		addButton.name = 'eventNote_addSub';
		addButton.color = FlxColor.GREEN;
		addButton.label.color = FlxColor.WHITE;
		addButton.resize(20, 20);		

		var moveLeftButton = newFlxUIButton(addButton.x + addButton.width + 20, addButton.y, '<', subEventLeft);
		moveLeftButton.name = 'eventNote_subLeft';
		moveLeftButton.label.color = FlxColor.WHITE;
		moveLeftButton.resize(20, 20);

		var moveRightButton = newFlxUIButton(moveLeftButton.x + moveLeftButton.width + 10, moveLeftButton.y, '>', subEventRight);
		moveRightButton.name = 'eventNote_subRight';
		moveRightButton.label.color = FlxColor.WHITE;
		moveRightButton.resize(20, 20);
		
		selectedEventText = new FlxText(addButton.x - 100, addButton.y - 6, (moveRightButton.x - addButton.x) + 186, 'No event stack selected');
		selectedEventText.y -= selectedEventText.height;
		selectedEventText.alignment = CENTER;

		////
		var td = simpleTip("Move left", "Select the left event.\nHold SHIFT to change the order of the selected event instead");
		td.anchor = new flixel.addons.ui.Anchor(0, 2, "center", "bottom", "center", "top");
		td.style.bodyWidth = 172;
		tooltips.add(moveLeftButton, td);
		
		var td = simpleTip("Move right", "Select the right event.\nHold SHIFT to change the order of the selected event instead");
		td.anchor = new flixel.addons.ui.Anchor(0, 2, "center", "bottom", "center", "top");
		td.style.bodyWidth = 172;
		tooltips.add(moveRightButton, td);

		tooltips.add(separateButton, simpleTip("Separate", "Separate the selected Sub-Event into its own event note"));

		/* wow thanks for the tip i would have never guessed otherwise */
		tooltips.add(addButton, oneLineTip("Add event", 100));
		tooltips.add(removeButton, oneLineTip("Remove event", 100));

		////
		tab_group_event.add(eventLabelStrumTime = new FlxText(eventStepperStrumTime.x, eventStepperStrumTime.y - 15, 0, 'Strum time:'));
		tab_group_event.add(eventStepperStrumTime);
		tab_group_event.add(separateButton);

		tab_group_event.add(eventDescText);

		tab_group_event.add(new FlxText(value1InputText.x, value1InputText.y - 20, 0, "Value 1:"));	
		tab_group_event.add(value1InputText);
		tab_group_event.add(new FlxText(value2InputText.x, value2InputText.y - 20, 0, "Value 2:"));
		tab_group_event.add(value2InputText);
		tab_group_event.add(new FlxText(eventDropDown.x, eventDropDown.y - 20, 0, "Event:"));
		tab_group_event.add(eventDropDown);

		tab_group_event.add(removeButton);
		tab_group_event.add(addButton);
		tab_group_event.add(moveLeftButton);
		tab_group_event.add(moveRightButton);
		tab_group_event.add(selectedEventText);

		UI_box.addGroup(tab_group_event);
	}

	var metronomeStepper:CustomFlxUINumericStepper;
	var metronomeOffsetStepper:CustomFlxUINumericStepper;

	var waveformTrackDropDown:FlxUIDropDownMenu;
	var waveformTrack:Null<FlxSound> = null;
	var trackVolumeSlider:FlxUISlider;

	function selectTrack(trackName:String){
		waveformTrack = soundTracksMap.get(trackName); 

		if (waveformTrack != null){
			waveformTrackDropDown.selectedId = trackName;

			trackVolumeSlider.value = waveformTrack.volume;
			trackVolumeSlider.visible = true;
		/*}else{
			trackVolumeSlider.visible = false;*/
		}
		
		doUpdateWaveform = true;
		_session.selectedTrack = trackName;
	}

	function changeSelectedTrackVolume(val:Float)
	{
		if (waveformTrack != null)
			waveformTrack.volume = val;
		/*else
			trace("Erm. No track is selected!");*/
		
		trackVolumeSlider.value = val;
	}

	function getSongPath(file:String = "") {
		var path = Reflect.field(_song, "_path");
		path = path==null ? file : Path.addTrailingSlash(Path.directory(path)) + file;
		trace(path);
		return path;
	}

	function addMetadataUI() {
		var tab_group = new FlxUI(null, UI_box);
		tab_group.name = 'Metadata';

		var songNameInputText = newFlxUIInputText(10, 30, 180, _song.metadata.songName);
		songNameInputText.name = "metadata_songName";

		var artistInputText = newFlxUIInputText(10, songNameInputText.y + 30, 180, _song.metadata.artist);
		artistInputText.name = "metadata_artist";

		var charterInputText = newFlxUIInputText(10, artistInputText.y + 30, 180, _song.metadata.charter);
		charterInputText.name = "metadata_charter";

		var modcharterInputText = newFlxUIInputText(10, charterInputText.y + 30, 180, _song.metadata.modcharter);
		modcharterInputText.name = "metadata_modcharter";

		var extraInfoInputText = newFlxUIInputText(10, modcharterInputText.y + 30, 180, (_song.metadata.extraInfo?.join(',') ?? ""));
		extraInfoInputText.name = "metadata_extraInfo";

		////
		// TODO: freeplay data shit idunno

		////
		function onOpenMetadata(resource) {
			var str:String = (resource:Bytes).toString();
			if (str != null && str.length > 0) {
				var data:Dynamic = Json.parse(str);
				_song.metadata = data; // kinda dangerous
				onLoadMetadata();

				songNameInputText.text = data.songName;
				artistInputText.text = data.artist;
				charterInputText.text = data.charter;
				modcharterInputText.text = data.modcharter;
				extraInfoInputText.text = (data.extraInfo?.join(',') ?? "");
			}
		}

		var loadButton = newFlxUIButton(10, extraInfoInputText.y + 30, "Load Metadata", function() {			
			FileUtil.showOpenDialog("Load Metadata", getSongPath("metadata.json"), ["JSON file", "*.json"], onOpenMetadata);
		});

		////
		var saveButton = newFlxUIButton(10, loadButton.y + 30, "Save Metadata", function()
		{
			_song.metadata.songName = songNameInputText.text;
			_song.metadata.artist = artistInputText.text;
			_song.metadata.charter = charterInputText.text;
			_song.metadata.modcharter = modcharterInputText.text;
			_song.metadata.extraInfo = extraInfoInputText.text.length == 0 ? [] : extraInfoInputText.text.split(',');

			var data:String = Json.stringify(_song.metadata, "\t");
			FileUtil.showSaveDialog(data, "Save Metadata", getSongPath("metadata.json"), ["JSON file", "*.json"]);
		});

		////
		tab_group.add(new FlxText(songNameInputText.x, songNameInputText.y - 15, 0, 'Song Name:'));
		tab_group.add(new FlxText(artistInputText.x, artistInputText.y - 15, 0, 'Artist:'));
		tab_group.add(new FlxText(charterInputText.x, charterInputText.y - 15, 0, 'Charter:'));
		tab_group.add(new FlxText(modcharterInputText.x, modcharterInputText.y - 15, 0, 'Modcharter:'));
		tab_group.add(new FlxText(extraInfoInputText.x, extraInfoInputText.y - 15, 0, 'Extra Info:'));
		
		tab_group.add(songNameInputText);
		tab_group.add(artistInputText);
		tab_group.add(charterInputText);
		tab_group.add(modcharterInputText);
		tab_group.add(extraInfoInputText);

		tab_group.add(loadButton);
		tab_group.add(saveButton);

		tab_group.add(new FlxText(10, saveButton.y + 30, UI_box.width - 20, 'NOTE: Metadata is saved and loaded as a separate file, it will not be included in the saved chart file!'));

		UI_box.addGroup(tab_group);
	}

	function addChartingUI() {
		var tab_group_chart = new FlxUI(null, UI_box);
		tab_group_chart.name = 'Editor';

		var col1X = 10;
		var col2X = 10 + 150;

		////////
		var trackNamesArray = ["None"];
		for (trackName in soundTracksMap.keys())
			trackNamesArray.push(trackName);

		waveformTrackDropDown = newFlxUIDropDownMenu(
			col1X, 80, 
			FlxUIDropDownMenu.makeStrIdLabelArray(trackNamesArray, false), 
			selectTrack
		);
		blockPressWhileScrolling.push(waveformTrackDropDown);

		trackVolumeSlider = new CustomFlxUISlider(
			this, 
			'_curTrackVolume', 
			col2X, 
			waveformTrackDropDown.y - 15, 
			0.0, 1.0, 
			115, 
			15, 
			5, 
			FlxColor.WHITE, 
			FlxColor.BLACK
		);
		trackVolumeSlider.nameLabel.text = 'Track Volume';
		trackVolumeSlider.setVariable = false;
		trackVolumeSlider.callback = changeSelectedTrackVolume;
		blockScrollWhileHovering.push(trackVolumeSlider);

		////////
		var xPos = col2X;
		var startY = 140;

		var sliderHitVol = new CustomFlxUISlider(this, 'hitsoundVolume', xPos, startY, 0, 1, 115, 15, 5, FlxColor.WHITE, FlxColor.BLACK);
		sliderHitVol.nameLabel.text = 'Hitsound Volume';
		sliderHitVol.value = hitsoundVolume;
		blockScrollWhileHovering.push(sliderHitVol);

		var sliderRate = new CustomFlxUISlider(this, 'playbackSpeed', xPos, startY + 65, 0.5, 3, 115, 15, 5, FlxColor.WHITE, FlxColor.BLACK);
		sliderRate.nameLabel.text = 'Playback Rate';
		sliderRate.value = playbackSpeed;
		blockScrollWhileHovering.push(sliderRate);

		////////
		var xPos = col1X;

		var playSoundBf = new FlxUICheckBox(xPos, startY, null, null, 'Play Hitsound (Player notes)', 100);
		playSoundBf.callback = () -> options.playSoundBf = playSoundBf.checked;
		playSoundBf.checked = options.playSoundBf == true;

		var playSoundDad = new FlxUICheckBox(xPos, startY + 30, null, null, 'Play Hitsound (Opponent notes)', 100);
		playSoundDad.callback = () -> options.playSoundDad = playSoundDad.checked;
		playSoundDad.checked = options.playSoundDad == true;
	
		var playSoundEvents = new FlxUICheckBox(xPos, startY + 60, null, null, 'Play Hitsound (Event notes)', 100);
		playSoundEvents.callback = () -> options.playSoundEvents = playSoundEvents.checked;
		playSoundEvents.checked = options.playSoundEvents == true;

		var panHitSounds = new FlxUICheckBox(xPos, startY + 90, null, null, 'Pan Hitsounds', 100);
		panHitSounds.callback = () -> options.panHitSounds = panHitSounds.checked;
		panHitSounds.checked = options.panHitSounds == true;

		////
		var yPos = startY + 120 + 30;

		var check_lockCurSection = new FlxUICheckBox(col1X, yPos, null, null, "Lock curSection", 120);
		check_lockCurSection.callback = () -> {lockCurSection = check_lockCurSection.checked;}
		check_lockCurSection.checked = lockCurSection == true;

		////////
		var metronome = new FlxUICheckBox(10, 24, null, null, "Enabled", 100);
		metronome.callback = () -> {metronomeEnabled = metronome.checked;}
		metronome.checked = metronomeEnabled == true;

		metronomeStepper = newFlxUINumericStepper(metronome.x + 100, metronome.y, 5, Conductor.bpm, 1, 9000, 3);
		metronomeStepper.name = "metronome_BPM";
		metronomeOffsetStepper = newFlxUINumericStepper(metronomeStepper.x + 100, metronomeStepper.y, 25, 0, 0, 1000, 1);
		blockPressWhileTypingOnStepper.push(metronomeStepper);
		blockPressWhileTypingOnStepper.push(metronomeOffsetStepper);

		////
		var preferencesButton:FlxUIButton = newFlxUIButton(300 / 2, 400 - 20, 'Preferences', function() {
			UI_box.selected_tab_id = "Preferences";
		});
		preferencesButton.x -= preferencesButton.width / 2;
		preferencesButton.y -= preferencesButton.height + 16;

		////
		tab_group_chart.add(sliderHitVol);
		tab_group_chart.add(sliderRate);

		tab_group_chart.add(playSoundEvents);
		tab_group_chart.add(playSoundDad);
		tab_group_chart.add(playSoundBf);

		tab_group_chart.add(panHitSounds);

		tab_group_chart.add(metronomeStepper);
		tab_group_chart.add(metronomeOffsetStepper);
		tab_group_chart.add(metronome);
		tab_group_chart.add(check_lockCurSection);

		tab_group_chart.add(new FlxText(metronome.x, metronome.y - 15, 0, 'Metronome'));
		tab_group_chart.add(new FlxText(metronomeStepper.x, metronomeStepper.y - 15, 0, 'M. BPM'));
		tab_group_chart.add(new FlxText(metronomeOffsetStepper.x, metronomeOffsetStepper.y - 15, 0, 'M. Offset (ms)'));

		tab_group_chart.add(new FlxText(waveformTrackDropDown.x, waveformTrackDropDown.y - 15, 0, "Track"));
		tab_group_chart.add(waveformTrackDropDown);
		tab_group_chart.add(trackVolumeSlider);

		tab_group_chart.add(preferencesButton);

		UI_box.addGroup(tab_group_chart);
	}

	function addPreferencesUI() {
		var tab_group = new FlxUI(null, UI_box);
		tab_group.name = 'Preferences';

		function color1Changed(v:FlxColor) {
			options.gridColor1 = v;
			reloadGridLayer(false);
			saveOptions();
		}

		function color2Changed(v:FlxColor) {
			options.gridColor2 = v;
			reloadGridLayer(false);
			saveOptions();
		}

		function bgColor1Changed(v:FlxColor) {
			options.bgColor1 = v;
			saveOptions();
			reloadBG();
		}

		var changeColor1 = new ColorPicker(0, 0, "Grid Color 1", color1Changed, options.gridColor1);
		var changeColor2 = new ColorPicker(0, 0, "Grid Color 2", color2Changed, options.gridColor2);

		var bgColor1 = new ColorPicker(0, 0, "BG Color", bgColor1Changed, options.bgColor1);

		var resetButt = newFlxUIButton('Reset');
		resetButt.color = 0xFFFF0000;
		resetButt.allowSwiping = false;
		resetButt.onUp.callback = function() {
			options.gridColor1 = 0xffe7e6e6;
			options.gridColor2 = 0xffd9d5d5;
			saveOptions();
			
			changeColor1.color = options.gridColor1;
			changeColor2.color = options.gridColor2;
			reloadGridLayer(false);
		}

		////

		var bgTextureInput = newFlxUIInputText(0, 0, 120, options.bgTexture);
		bgTextureInput.callback = function(text:String, action:String) {
			if (action != "enter" && action != "focuslost")
				return;

			if (reloadBG(text)) {
				options.bgTexture = text;
				saveOptions();
			}else {
				bgTextureInput.text = options.bgTexture;
			}
		}
		bgTextureInput.focusLost = () -> bgTextureInput.callback(bgTextureInput.text, "focuslost");

		var check_coolBG = new FlxUICheckBox(0, 0, null, null, "Cool BG", 100);
		check_coolBG.callback = function() {
			options.bgIsCool = check_coolBG.checked;
			reloadBG();
		};
		check_coolBG.checked = options.bgIsCool == true;

		////
		function makeOptionCheckbox(field:String, label:String, ?tip:String) {
			var check = new FlxUICheckBox(0, 0, null, null, label, 100);
			check.callback = function() {
				Reflect.setField(options, field, check.checked);
			};
			check.checked = Reflect.field(options, field) == true;

			if (tip != null) {
				var tooltip = simpleTip(label, tip);
				tooltips.add(check.button, tooltip);
			}

			return check;
		}

		var check_vsliceMouseMode = makeOptionCheckbox("vsliceMouseMode", "V-Slice Mouse Mode", "Left click selects a note, right click removes a note");
		var check_mouseScrollingQuant = makeOptionCheckbox("mouseScrollingQuant", "Mouse Scrolling Quantization", "Using the mouse scroll wheel snaps your position to the selected beat snap");
		var check_vortex = makeOptionCheckbox("vortex", "Vortex Editor", "Shows a visualization of the note's receptors on the strum line");
		var check_zeroIndexedBpms = makeOptionCheckbox("zeroIndexedBpms", "Zero indexed BPMs", "On songs with BPM changes, count the amount of changes, making the count start at 0 instead of 1");

		////
		changeColor1.setPosition(10, 26);
		changeColor2.setPosition(10, changeColor1.y + 20);
		bgColor1.setPosition(10, changeColor2.y + 20);
		resetButt.setPosition(10, bgColor1.y + 24);
		bgTextureInput.setPosition(changeColor1.x + 150, changeColor1.y);
		check_coolBG.setPosition(bgTextureInput.x, bgTextureInput.y + 20);

		check_vsliceMouseMode.setPosition(10, resetButt.y + 40);
		check_mouseScrollingQuant.setPosition(10, check_vsliceMouseMode.y + 30);
		check_vortex.setPosition(10, check_mouseScrollingQuant.y + 30);
		check_zeroIndexedBpms.setPosition(10, check_vortex.y + 30);

		////
		tab_group.add(new FlxText(changeColor1.x, changeColor1.y - 16, 'Colors'));
		tab_group.add(changeColor1);
		tab_group.add(changeColor2);
		tab_group.add(resetButt);
		tab_group.add(new FlxText(bgTextureInput.x, bgTextureInput.y - 16, 'BG Texture'));
		tab_group.add(bgTextureInput);
		tab_group.add(check_coolBG);
		tab_group.add(bgColor1);
		tab_group.add(check_vsliceMouseMode);
		tab_group.add(check_mouseScrollingQuant);
		tab_group.add(check_vortex);
		tab_group.add(check_zeroIndexedBpms);

		UI_box.addGroup(tab_group);
	}

	function addTracksUI() {
		var tab_group_tracks = new FlxUI(null, UI_box);
		tab_group_tracks.name = 'Tracks';

		var instInput = newFlxUIInputText(10, 30, 200, _song.tracks.inst.join(','));
		instInput.name = "tracks_inst";

		_song.tracks.player ??= [];
		var playInput = newFlxUIInputText(10, 60, 200, _song.tracks.player.join(','));
		playInput.name = "tracks_player";

		_song.tracks.opponent ??= [];
		var oppInput = newFlxUIInputText(10, 90, 200, _song.tracks.opponent.join(','));
		oppInput.name = "tracks_opponent";

		var reloadButton = newFlxUIButton(10, 120, "Reload Audio", function() {
			loadTracks();

			var trackNamesArray = ["None"];
			for (trackName in soundTracksMap.keys())
				trackNamesArray.push(trackName);

			waveformTrackDropDown.setData(FlxUIDropDownMenu.makeStrIdLabelArray(trackNamesArray, false));
			
			selectTrack(_session.selectedTrack);
		});

		tab_group_tracks.add(new FlxText(10, instInput.y - 15, 0, 'Instrumental Tracks'));
		tab_group_tracks.add(instInput);
		tab_group_tracks.add(new FlxText(10, playInput.y - 15, 0, 'Player Tracks'));
		tab_group_tracks.add(playInput);
		tab_group_tracks.add(new FlxText(10, oppInput.y - 15, 0, 'Opponent Tracks'));
		tab_group_tracks.add(oppInput);
		tab_group_tracks.add(reloadButton);
		tab_group_tracks.add(new FlxText(10, reloadButton.y + 45, 0, 'Separate multiple tracks with a comma\nEx: "Voices1,Voices2"'));
		
		UI_box.addGroup(tab_group_tracks);
	}

	var tracksCompleted:Bool = false;

	function loadTracks():Void
	{
		Conductor.pauseSong();
		Conductor.songPosition = sectionStartTime();

		soundTracksMap.clear();
		while (tracks.length > 0)
			tracks.pop().destroy();

		songLength = 0.0;

		var songTrackNames:Array<String> = [];

		for (groupName in Reflect.fields(_song.tracks)) {
			var trackGroup:Array<String> = Reflect.field(_song.tracks, groupName);
			for (trackName in trackGroup) {
				if (soundTracksMap.exists(trackName))
					continue;

				soundTracksMap.set(trackName, null);
				songTrackNames.push(trackName);
			}
		}

		inline function createMusicTrack() {
			var newTrack = new FlxSound();
			newTrack.context = MUSIC;
			newTrack.exists = true;
			FlxG.sound.list.add(newTrack);
			return newTrack;
		}

		for (trackName in songTrackNames) {
			var file:FlxSoundAsset = {
				if (PlayState.song != null)
					PlayState.song.getTrackSound(trackName);
				else
					Paths.track(songId, trackName);
			}

			if (file == null || (file is Sound && (file:Sound).length <= 0)) 
				continue;

			var newTrack = createMusicTrack();
			newTrack.loadEmbedded(file);
			newTrack.time = Conductor.songPosition;
			
			songLength = Math.max(songLength, newTrack.length);

			soundTracksMap.set(trackName, newTrack);
			tracks.push(newTrack);
		}
		
		inst = soundTracksMap.get(_song.tracks.inst[0]);
		if (inst == null)
			inst = createMusicTrack();
		else
			inst.volume = (tracks.length == 1) ? 1.0 : 0.6;
		
		for (id => track in soundTracksMap) {
			if (track == null)
				trace('Failed to load track: ' + id);
			else if (_session.trackVolumes.exists(id))
				track.volume = _session.trackVolumes[id];
			else
				_session.trackVolumes[id] = track.volume;
		}
	}

	function updateKeyCount(count:Int) {
		PlayState.keyCount = _song.keyCount = Math.ceil(Math.max(1, count));
		NoteAnimations.refreshKeyAnimations(_song.keyCount);
		NoteAnimations.remap4KArray(_song.keyCount, defaultNoteColours, noteColours);

		doUpdateGridLayer = true;
		doUpdateGridObjects = true;
		updateStrumline();
		adjustCamPos();
		updateHeads();
	}

	function adjustCamPos() {
		camPos.x = GRID_SIZE * (1 + _song.keyCount);

		var boxWidth = 300;
		var chart_grid_end = FlxG.width / 2 + GRID_SIZE * _song.keyCount;

		var ui_width_grid_snapped = Math.ceil(boxWidth / GRID_SIZE) * GRID_SIZE;
		var chart_grid_offset = ui_width_grid_snapped - boxWidth;

		var ui_start = chart_grid_end + chart_grid_offset;
		var ui_end = chart_grid_end + ui_width_grid_snapped + boxWidth;

		var ui_space_leftover = (FlxG.width - chart_grid_end) - ui_width_grid_snapped;
		
		if (ui_space_leftover < 0){
			ui_start += ui_space_leftover;
			camPos.x -= ui_space_leftover;
		}else if (ui_space_leftover <= GRID_SIZE * 2){
			ui_start += ui_space_leftover / 2;
		}else if (ui_space_leftover > GRID_SIZE * 2){
			ui_start += ui_space_leftover - GRID_SIZE;
		}

		UI_box.setPosition(ui_start, 25);

		historyDisplay.setPosition(
			UI_box.x + UI_box.width - 250,
			FlxG.height - progressBG.height - 5 - 16 * 10
		);
	}

	private function updateDiscordRPC() {
		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence({details: "Chart Editor", state: _song.metadata.songName});
		#end
	}

	override function getEvent(id:String, sender:Dynamic, data:Dynamic, ?params:Array<Dynamic>)
	{
		var name:Null<String> = sender.name;

		if (id == FlxUICheckBox.CLICK_EVENT)
		{
			var check:FlxUICheckBox = cast sender;
			switch (name)
			{
				case 'check_mustHit':
					new ChangeMustHitSectionAction(curSection, FlxG.keys.pressed.CONTROL);

					doUpdateGridObjects = true;
					updateHeads();
				case 'check_gf':
					_song.notes[curSection].gfSection = check.checked;

					doUpdateGridObjects = true;
					updateHeads();
				case 'check_changeBPM':
					_song.notes[curSection].bpm = stepperSectionBPM.value;
					_song.notes[curSection].changeBPM = check.checked;
					
					Conductor.mapBPMChanges(_song);
					doUpdateGridObjects = true;
					updateNoteSteps();
					updateEventSteps();

				case "check_altAnim":
					_song.notes[curSection].altAnim = check.checked;
			}
		}
		else if (id == FlxUINumericStepper.CHANGE_EVENT)
		{
			var nums:FlxUINumericStepper = cast sender;
			switch(name) {
				case 'metronome_BPM':
					metroInterval = (60 / nums.value) * 1000;

				case 'section_beats':
					_song.notes[curSection].sectionBeats = nums.value;
					doUpdateGridLayer = true;
					doUpdateGridObjects = true;
					updateNoteSteps();
					updateEventSteps();
				
				case 'song_keyCount':
					updateKeyCount(Std.int(nums.value));
				case 'song_speed':
					_song.speed = nums.value;
				
				case 'song_bpm':
					_song.bpm = nums.value;
					Conductor.mapBPMChanges(_song);
					doUpdateGridObjects = true;
					updateNoteSteps();
					updateEventSteps();

				case 'eventNote_strumTime':
					if (curSelectedEvent != null) {
						function setStrumTime(v:Float) {
							curSelectedEvent.strumTime = v;
							doUpdateGridObjects = true;
							updateEventSteps();
						}
						new DynamicAction(
							setStrumTime.bind(nums.value),	
							setStrumTime.bind(curSelectedEvent.strumTime),
							"Change Event Time"
						);
					} else {
						sender.value = 0;
					}

				case 'note_strumTime':
					if (selectedNotes.length > 0) {
						// ChangeStrumTimeAction
						function setStrumTime(v:Float) {
							selectedNotes.strumTime = v;
							doUpdateGridObjects = true;
							updateNoteSteps();
						}
						new DynamicAction(
							setStrumTime.bind(nums.value), 
							setStrumTime.bind(selectedNotes.strumTime),
							"Change Note Strum Time"
						);
					} else {
						sender.value = 0;
					}
				
				case 'note_susLength':
					if (selectedNotes.length > 0) {
						// Length can't go below 0, so if you're changing the length of multiple notes with differing initial lengths then yeah, hard to reverse.
						new GroupAction(
							"Change Hold Length",
							[for (note in selectedNotes)
								new ChangeSustainAction(note, nums.value, true)
							]
						);
						
					} else {
						sender.value = 0;
					}

				case 'section_bpm':
					_song.notes[curSection].bpm = nums.value;
					Conductor.mapBPMChanges(_song);
					doUpdateGridObjects = true;
					updateNoteSteps();
			}
		}
		else if(id == FlxUIInputText.CHANGE_EVENT) {
			var sender:FlxUIInputText = cast sender;
			switch (name) {
				case 'song_songId':
					_song.song = sender.text;

				case 'song_arrowSkin':
					PlayState.arrowSkin = _song.arrowSkin = sender.text;

				case 'song_noteSplashes':
					PlayState.splashSkin = _song.splashSkin = sender.text;

				case 'event_value1':
					if (curSelectedEvent != null) {
						curSelectedEvent.subEventsData[subEventIdx][1] = sender.text;
						doUpdateGridObjects = true;
					}

				case 'event_value2':
					if (curSelectedEvent != null) {
						curSelectedEvent.subEventsData[subEventIdx][2] = sender.text;
						doUpdateGridObjects = true;
					}

				case 'metadata_songName':
					_song.metadata.songName = sender.text;
					updateDiscordRPC();
				case 'metadata_artist':
					_song.metadata.artist = sender.text;
				case 'metadata_charter':
					_song.metadata.charter = sender.text;
				case 'metadata_modcharter':
					_song.metadata.modcharter = sender.text;
				case 'metadata_extraInfo':
					_song.metadata.extraInfo = sender.text.length == 0 ? [] : sender.text.split(',');
				
				case 'tracks_inst':
					_song.tracks.inst = sender.text.split(',');
				case 'tracks_player':
					_song.tracks.player = sender.text.split(',');
				case 'tracks_opponent':
					_song.tracks.opponent = sender.text.split(',');
			}	
		}
		else if (id == FlxUISlider.CHANGE_EVENT)
		{
			var sender:CustomFlxUISlider = cast sender;

			
		}

		// FlxG.log.add(id + " WEED " + sender + " WEED " + data + " WEED " + params);
	}

	function getSectionStartTime(sec:Int):Float
	{
		var daBPM:Float = _song.bpm;
		var daPos:Float = 0;

		for (i in 0...sec)
		{
			if(_song.notes[i] == null)
				continue;
			
			if (_song.notes[i].changeBPM)
				daBPM = _song.notes[i].bpm;
			
			daPos += getSectionBeats(i) * (1000 * 60 / daBPM);
		}
		return daPos;
	}

	function getSectionStartStep(sec:Int):Float
	{
		var daStep:Float = 0;
		for (i in 0...sec)			
			daStep += getSectionBeats(i) * 4;

		return daStep;
	}

	inline function sectionStartTime(add:Int = 0):Float
		return getSectionStartTime(curSection + add);
	
	function snapTime(time:Float, snap:Float) {
		var bmpEventTime = Conductor.getBPMFromSeconds(time).songTime;
		return CoolMath.snap(time - bmpEventTime, snap) + bmpEventTime;
	}

	function changeQuantization(value:Int = 0, isAbs = false) {
		curQuant = isAbs ? value : CoolUtil.updateIndex(curQuant, value, quantizations.length);
		quantizationMult = 16 / quantizations[curQuant];
		
		quantTxt.text = "Beat Snap: 1 / " + quantizations[curQuant];
		quantArrowColorSwap.setHSBIntArray(ClientPrefs.quantHSV[curQuant]);
	}

	var lastMetroBeat:Int = -1;
	var metroInterval:Float = 0;

	var selectionBoxSpr:FlxSprite;
	var selectionOrigin:FlxPoint;
	var colorSine:Float = 0;
	//// sustain note dragging 
	var startDummyY:Null<Float> = null;
	var curDummyY:Null<Float> = null;

	// pause tracks and set them to the conductor song position
	inline function pauseTracks()
		Conductor.pauseSong();

	// set tracks to the conductor song position and play them
	inline function resumeTracks()
		Conductor.resumeSong();

	override function updateSongPosition(?_:FlxSound) {
		//Conductor.songSyncMode = LAST_MIX; // fuck it let's see how it behaves
		Conductor.update();
	}

	override function updateSteps() {
		var oldStep:Int = Conductor.curStep;
		Conductor.updateSteps();
		var curStep:Int = Conductor.curStep;

		if (oldStep != curStep) {
			if (curStep > 0) {
				stepHit();
				if (curStep % 4 == 0)
					beatHit();
			}

			/*
			if (PlayState.SONG != null) {
				if (oldStep < curStep)
					updateSection();
				else
					rollbackSection();
			}
			*/
		}
	}

	var inputBlocked = false;
	function checkIsTyping():Bool {
		for (stepper in blockPressWhileTypingOnStepper) {
			@:privateAccess
			var leText:Dynamic = stepper.text_field;
			var leText:FlxUIInputText = leText;
			if (leText.hasFocus)
				return true;
		}

		for (dropDownMenu in blockPressWhileScrolling) {
			if (dropDownMenu.dropPanel.visible)
				return true;
		}

		return false;
	}

	function checkCanMouseScroll():Bool {
		if (historyDisplay.exists && FlxG.mouse.overlaps(historyDisplay))
			return false;

		for (dropDownMenu in blockPressWhileScrolling) {
			if (dropDownMenu.header.button.status == FlxButton.HIGHLIGHT)
				return false;
			if (FlxG.mouse.overlaps(dropDownMenu.dropPanel))
				return false;
		}

		for (slider in blockScrollWhileHovering) {
			@:privateAccess
			if (slider._justHovered)
				return false;
		}

		for (stepper in blockPressWhileTypingOnStepper) {
			if (stepper.hoveringText)
				return false;
		}

		return true;
	}

	override function update(elapsed:Float)
	{
		if (_song == null) {
			super.update(elapsed);
			return;
		}

		if (Conductor.playing)
			updateSongPosition();

		if (!lockCurSection) {
			if (Conductor.songPosition > songLength) {
				//trace('Went past song duration: (${Conductor.songPosition} / $songLength), going back to first section');
				changeSection(0, true);
			}
			else if (Conductor.songPosition < 0) {
				Conductor.songPosition += songLength;
				changeSection(_song.notes.length - 1);
			}
			else if (Conductor.songPosition >= currentSectionEnd) {
				while (Conductor.songPosition >= currentSectionEnd) {
					var nextSection:Int = curSection + 1;
					if (_song.notes[nextSection] == null) {
						var sb = _song.notes[curSection].sectionBeats;
						pushSection(sb);
					}
					curSection = nextSection;
					currentSectionEnd = sectionStartTime(1);
				}
				currentSectionStart = sectionStartTime();
				onSectionChange();
			}
			else if (Conductor.songPosition < currentSectionStart) {
				while (Conductor.songPosition < currentSectionStart) {
					curSection = curSection - 1;
					currentSectionStart = sectionStartTime();
				}
				currentSectionEnd = sectionStartTime(1);
				onSectionChange();
			}
		}

		updateSteps();

		bpmTxt.text =
		"Time: " + FlxMath.roundDecimal(Conductor.songPosition / 1000, 2) + " / " + FlxMath.roundDecimal(songLength / 1000, 2) +
		"\n" +
		'\nBPM: ${Conductor.bpm}' + (
			if (Conductor.bpmChangeMap.length <= 1) 
				''
			else if (options.zeroIndexedBpms)	
				' (${curBPMChangeIndex} / ${Conductor.bpmChangeMap.length - 1})'
			else
				' (${curBPMChangeIndex + 1} / ${Conductor.bpmChangeMap.length})'
		) +
		'\nSection: $curSection' +
		"\nBeat: " + floorDecimal(curDecBeat, 2) +
		'\nStep: $curStep';

		progressBar.minLabel.text = formatTime(Conductor.songPosition);

		////
		if (doUpdateGridLayer) {
			doUpdateGridLayer = false;
			reloadGridLayer(true);
		}
		if (doUpdateGridObjects) {
			doUpdateGridObjects = false;
			updateGridObjects();
		}
		if (doUpdateWaveform) {
			doUpdateWaveform = false;
			updateWaveform();
		}
		if (doUpdateNoteUI) {
			doUpdateNoteUI = false;
			updateNoteUI();
		}

		strumLineUpdateY();

		updateMouse(elapsed);

		if (checkIsTyping() != inputBlocked) {
			inputBlocked = !inputBlocked;
			FNFGame.specialKeysEnabled = !inputBlocked;
		}

		if (!inputBlocked) {
			updateKeys(elapsed);
		}

		////
		if (strumLineNotes.visible = quantArrow.visible = options.vortex) {
			var alpha = Conductor.playing ? 1 : 0.35;
			for (receptor in strumLineNotes){
				receptor.y = strumLine.y;
				receptor.alpha = alpha;
			}
		}

		////
		var sineColor:Float = 0.7 - 0.3 * Math.cos(Math.PI * colorSine);
		var sineColor:Int = Math.round(sineColor * 255);
		var sineColor = FlxColor.fromRGB(sineColor, sineColor, sineColor);
		colorSine += elapsed;

		playedSound.resize(0);
		curRenderedNotes.forEachAlive(function(note:EditorNote) {
			if (selectedNotes.contains(note.chartData) /*|| note.chartData == curSelectedEvent*/)
				note.color = sineColor;
			else
				note.color = 0xFFFFFFFF;
			
			if (note.strumTime <= Conductor.songPosition) {
				if (inst.playing && !note.wasGoodHit) {
					var strum:StrumNote = strumLineNotes.getFirst(strum -> (strum.exists && strum.ID == note.realColumn));
					
					if (note.column >= 0) {
						if (!note.ignoreNote) {
							var mustPress = note.realColumn < _song.keyCount;
							var soundAllowed = !note.hitsoundDisabled && (mustPress ? options.playSoundBf : options.playSoundDad);
							if (soundAllowed && playedSound[note.realColumn] != true) {
								(options.panHitSounds ? (mustPress ? plrHitsound : oppHitsound) : hitsound).play(true);
								playedSound[note.realColumn] = true;
							}
						}
					}else {
						if (options.playSoundEvents)
							hitsound.play(true);
					}

					if (strum != null) {
						strum.playAnim('confirm', true, note);
						strum.resetAnim = ((note.sustainLength / 1000) + 0.15) / Conductor.pitch;
					}
				}

				note.wasGoodHit = true;
				note.alpha = 0.4;
			}else {
				note.wasGoodHit = false;
				note.alpha = 1;
			}
		});

		if (metronomeEnabled && Conductor.playing) {
			var bpm = Conductor.bpmChangeMap[curBPMChangeIndex];
			var curTime:Float = metronomeOffsetStepper.value + Conductor.songPosition - bpm.songTime;
			var metroBeat:Int = bpm.stepTime * 4 + Math.floor(curTime / metroInterval);

			if (metroBeat != lastMetroBeat) {
				FlxG.sound.play(Paths.sound('Metronome_Tick'));
				lastMetroBeat = metroBeat;
			}
		}

		super.update(elapsed);
	}

	function updateKeys(elapsed:Float) {
		if (FlxG.keys.pressed.CONTROL) {
			if (FlxG.keys.justPressed.Z) {
				undo();
			}
			if (FlxG.keys.justPressed.Y) {
				redo();
			}
			if (FlxG.keys.justPressed.S) {
				saveChartFile();
			}
			if (FlxG.keys.justPressed.Q) {
				snapSelectedNotes();
			}
			if (FlxG.keys.justPressed.O) {
				openSongSelect();
			}
			if (FlxG.keys.justPressed.M) {
				new ChangeMustHitSectionAction(curSection, true);
			}	
			return;
		}

		if (FlxG.keys.justPressed.M) {
			new ChangeMustHitSectionAction(curSection, false);
		}	

		if (selectedNotes.length > 0) {
			var change = 0;
			if (FlxG.keys.justPressed.E)
				change++;
			if (FlxG.keys.justPressed.Q)
				change--;
			if (change != 0) {
				new GroupAction(
					"Change Hold Length",
					[for (note in selectedNotes)
						new ChangeSustainAction(note, change * Conductor.stepCrochet, false)
					]
				);
			}

			if (FlxG.keys.justPressed.DELETE) {
				new GroupAction(
					"Remove Notes",
					[for (obj in selectedNotes.copy()) {
						if (NoteData.isNoteData(obj))
							new RemoveNoteAction(curSection, cast obj);
						else
							new RemoveEventNoteAction(cast obj);
					}]
				);
			}
		}

		if(FlxG.keys.justPressed.Z && curZoom > 0) {
			--curZoom;
			updateZoom();
		}
		if(FlxG.keys.justPressed.X && curZoom < zoomList.length-1) {
			curZoom++;
			updateZoom();
		}

		if (FlxG.keys.justPressed.TAB) {
			if (FlxG.keys.pressed.SHIFT) {
				if (--UI_box.selected_tab < 0)
					UI_box.selected_tab = UI_box.get_numTabs() - 1;
			} else {					
				if (++UI_box.selected_tab < 0)
					UI_box.selected_tab = 0;
			}
		}

		if (FlxG.keys.justPressed.SPACE)
			(Conductor.playing) ? pauseTracks() : resumeTracks();

		if (FlxG.keys.justPressed.R)
			changeSection(FlxG.keys.pressed.SHIFT ? 0 : curSection, true);

		if (FlxG.keys.pressed.W || FlxG.keys.pressed.S)
		{
			var mult:Float = (FlxG.keys.pressed.S) ? 1.0 : -1.0;
			if (FlxG.keys.pressed.CONTROL) mult *= 0.25;
			else if (FlxG.keys.pressed.SHIFT) mult *= 4;

			pauseTracks();
			Conductor.songPosition += 720 * elapsed * mult;
		}

		//
		if(FlxG.keys.justPressed.RIGHT){
			changeQuantization(1);
		}
		else if(FlxG.keys.justPressed.LEFT){
			changeQuantization(-1);
		}

		//ARROW VORTEX SHIT NO DEADASS
		if(options.vortex){
			var controlArray:Array<Bool> = [
				FlxG.keys.justPressed.ONE, FlxG.keys.justPressed.TWO, FlxG.keys.justPressed.THREE, FlxG.keys.justPressed.FOUR,
				FlxG.keys.justPressed.FIVE, FlxG.keys.justPressed.SIX, FlxG.keys.justPressed.SEVEN, FlxG.keys.justPressed.EIGHT
			];
			var holdArray:Array<Bool> = [
				FlxG.keys.pressed.ONE, FlxG.keys.pressed.TWO, FlxG.keys.pressed.THREE, FlxG.keys.pressed.FOUR,
				FlxG.keys.pressed.FIVE, FlxG.keys.pressed.SIX, FlxG.keys.pressed.SEVEN, FlxG.keys.pressed.EIGHT
			];

			if (heldNotesVortex.length > 0)
			{
				var doUpdate:Bool = false;

				for(i in 0...holdArray.length){
					if (holdArray[i]){
						var note = heldNotesVortex[i];
						if (note != null){
							note.sustainLength = CoolMath.snap(Conductor.songPosition - note.strumTime, Conductor.stepCrochet);
							doUpdate = true;
						}
					}else {
						heldNotesVortex[i] = null;
					}
				}

				if (doUpdate) {
					doUpdateNoteUI = true;
					doUpdateGridObjects = true;
				}
			}

			for (i in 0...controlArray.length)
			{
				if (controlArray[i]) {
					var delnote = false;

					if (strumLineNotes.members[i].overlaps(curRenderedNotes)) {
						var c:Int =i%_song.keyCount;
						var p = FlxPoint.get(strumLineNotes.members[i].x + 1, strumLine.y + 1);
						for (note in curRenderedNotes) {
							if (note != null && note.exists && note.alive) {
								if (note.column == c && note.overlapsPoint(p)) {
									//trace('tryin to delete note...');
									deleteNote(note);
									delnote = true;
									break;
								}
							}
						}
						p.put();
					}

					if (!delnote)
						addNote(Conductor.songPosition, i, currentNoteType, false);
				}
			}
		}	

		if (FlxG.keys.justPressed.UP || FlxG.keys.justPressed.DOWN) {
			pauseTracks();

			var snap:Float = Conductor.stepCrochet * quantizationMult;
			var feces:Float = snapTime(Conductor.songPosition, snap) + (FlxG.keys.justPressed.UP ? -snap : snap);

			FlxTween.tween(Conductor, {songPosition: feces}, 0.1, {ease: FlxEase.circOut});
		}
		
		var shiftThing:Int = 1;
		if (FlxG.keys.pressed.SHIFT)
			shiftThing = 4;

		for (i in curSection ... curSection + shiftThing + 1) {
			if (_song.notes[i] == null) {
				if (getSectionStartTime(i) < inst.length)
					insertSection(i);
			}
		}

		if (FlxG.keys.justPressed.A) {
			var nextSection:Int = curSection - shiftThing;
			if (nextSection < 0) nextSection += _song.notes.length;
			changeSection(nextSection);
		}
		if (FlxG.keys.justPressed.D) {
			var nextSection:Int = (curSection + shiftThing) % _song.notes.length;
			changeSection(nextSection);
		}
		
		if (FlxG.keys.justPressed.F1) {
			tipGroup.exists = !tipGroup.exists;
			txtGroup.exists = !tipGroup.exists;
		}
		
		if (FlxG.keys.justPressed.F6) {
			historyDisplay.exists = !historyDisplay.exists;
			options.showHistoryDisplay = historyDisplay.exists;
		}

		if (FlxG.keys.justPressed.ENTER) {
			autosaveSong();
			_song.events.sort(sortEventsByTime);
			PlayState.SONG = _song;
			PlayState.chartingMode = true;

			if (FlxG.keys.pressed.SHIFT)
				PlayState.startOnTime = Conductor.songPosition;

			FlxG.sound.pause();

			LoadingState.loadAndSwitchState(new PlayState());
		}
		else if (FlxG.keys.justPressed.ESCAPE) {
			showWarning('Go back to the menus?\n\nUnsaved progress will be lost', function() {
				PlayState.chartingMode = false;
				MusicBeatState.switchState(new funkin.states.editors.MasterEditorMenu());
				MusicBeatState.playMenuMusic(true);
			});
		}
	}

	function updateMouse(elapsed:Float) {
		FlxG.mouse.visible = true; //cause reasons. trust me

		var movedDummyY:Bool = false;
		var onIcons:Bool = FlxG.mouse.overlaps(iconBG);
		var onTimeBar:Bool = !onIcons && FlxG.mouse.overlaps(progressBG);
		var onGrid:Bool = !onIcons && !onTimeBar && !FlxG.mouse.overlaps(progressBG)
			&& FlxG.mouse.x >= gridBG.x
			&& FlxG.mouse.x < gridBG.x + gridBG.width
			&& FlxG.mouse.y >= gridBG.y
			&& FlxG.mouse.y < gridBG.y + gridBG.height;

		if (onIcons && FlxG.mouse.justPressed) {
			var mhs = _song.notes[curSection].mustHitSection;
			if (FlxG.mouse.overlaps(mhs ? rightIcon : leftIcon))
				new ChangeMustHitSectionAction(curSection, FlxG.keys.pressed.CONTROL);
		}

		if (onGrid){
			dummyArrow.visible = true;
			dummyArrow.x = Math.floor(FlxG.mouse.x / GRID_SIZE) * GRID_SIZE;

			var gridMult = GRID_SIZE * quantizationMult;
			var rawGridY = FlxG.mouse.y / gridMult;
			var gridY = Math.floor(rawGridY);

			dummyArrow.y = (FlxG.keys.pressed.SHIFT) ? FlxG.mouse.y : (gridY * gridMult);

			if (FlxG.mouse.pressed){
				movedDummyY = (curDummyY != (curDummyY = (FlxG.keys.pressed.SHIFT) ? rawGridY : gridY * quantizationMult)); // wtf
				startDummyY ??= curDummyY;
			}

		}else{
			dummyArrow.visible = false;
			curDummyY = null;
		}

		if(FlxG.mouse.pressed) {
			if (movedDummyY && heldNotesClick.length > 0) {
				var doUpdate:Bool = false;

				// how much time does a grid block occupy
				var gridTime:Float = Conductor.stepCrochet / zoomList[curZoom];
				// time at which the mouse is standing on the grid
				var clickTime:Float = sectionStartTime() + curDummyY * gridTime;

				for (note in heldNotesClick){
					if (note == null) continue;
									
					var len:Float = Math.max(0, clickTime - note.strumTime);
					note.sustainLength = FlxG.keys.pressed.SHIFT ? len : CoolMath.snap(len, gridTime);
					doUpdate = true;
				}

				if (doUpdate) {
					doUpdateNoteUI = true;
					doUpdateGridObjects = true;
				}
			}

		}else {
			heldNotesClick.resize(0);
			startDummyY = null;
			curDummyY = null;
		}

		var overlappedObj:EditorNote = null;
		var startSelectionBox:Bool = false;

		inline function getOverlappedNote():EditorNote {
			var note:EditorNote = null;
			for (obj in curRenderedNotes) {
				if (FlxG.mouse.overlaps(obj)) {
					note = obj;
					break;
				}
			}
			return note;
		}

		inline function setNoteNoteType(note:EditorNote, noteType:String) {
			if (note.column < 0)
				return;
			new ChangeNoteTypeAction(note.chartData, noteType);
		}

		inline function selectObject(obj:EditorNote, additional:Bool = false) {
			if (obj.column < 0) {
				curSelectedEvent = obj.chartData;
				subEventIdx = Std.int(curSelectedEvent.subEventsData.length) - 1;
				changeEventSelected();
			}

			if (additional)
				new SelectNoteAction(obj.chartData);
			else {
				// too lazy
				if (!(selectedNotes.length == 1 && obj.chartData == selectedNotes.array[0]))
					new SelectNotesAction([obj.chartData]);
				startSelectionBox = true;
			}
		}

		inline function deselectEverything() {
			new SelectNotesAction([]);
		}

		inline function placeGridObject() {
			var noteTime:Float = gridPosToTime(dummyArrow.y);
			var column:Int = Math.floor(FlxG.mouse.x / GRID_SIZE) - 1;
			(column < 0) ? addEvent(noteTime) : addNote(noteTime, column, null, true);
		}

		function vsliceModeInput() {
			if (FlxG.mouse.justPressed) {
				if (FlxG.keys.pressed.CONTROL || FlxG.keys.pressed.ALT)
					startSelectionBox = true;
				else if ((overlappedObj = getOverlappedNote()) != null)
					selectObject(overlappedObj);
				else if (onGrid)
					placeGridObject();
				else if (!FlxG.mouse.overlaps(UI_box)) 
					startSelectionBox = true;
			}else if (FlxG.mouse.pressedRight) {
				if ((overlappedObj = getOverlappedNote()) != null)
					deleteNote(overlappedObj);
				else if (FlxG.mouse.justPressedRight)
					deselectEverything();
			}
		}

		function classicModeInput() {
			if (FlxG.mouse.justPressed) {
				if ((overlappedObj = getOverlappedNote()) != null) {
					if (FlxG.keys.pressed.CONTROL) 
						selectObject(overlappedObj, true);
					else if (FlxG.keys.pressed.ALT)
						setNoteNoteType(overlappedObj, currentNoteType);
					else
						deleteNote(overlappedObj);
				}
				else if (onGrid)
					placeGridObject();
				else if (!onTimeBar && !FlxG.mouse.overlaps(UI_box)) {
					//deselectEverything();
					startSelectionBox = true;
				}
			}
		}

		if (options.vsliceMouseMode) 
			vsliceModeInput();
		else
			classicModeInput();

		////
		if (startSelectionBox) {
			var mousePos = FlxG.mouse.getWorldPosition(FlxG.camera);
			selectionOrigin = mousePos.clone();
		}

		if (selectionOrigin == null) {
			// No selection has been initiated
		}
		else if (FlxG.mouse.pressed) {
			// Update selection boxxx
			var mousePos = FlxG.mouse.getWorldPosition(FlxG.camera);			
			
			if (mousePos.x > selectionOrigin.x) {
				selectionBoxSpr.x = selectionOrigin.x;
				selectionBoxSpr.scale.x = mousePos.x - selectionOrigin.x;
			}else {
				selectionBoxSpr.x = mousePos.x;
				selectionBoxSpr.scale.x = selectionOrigin.x - mousePos.x;
			}

			if (mousePos.y > selectionOrigin.y) {
				selectionBoxSpr.y = selectionOrigin.y;
				selectionBoxSpr.scale.y = mousePos.y - selectionOrigin.y;
			}else {
				selectionBoxSpr.y = mousePos.y;
				selectionBoxSpr.scale.y = selectionOrigin.y - mousePos.y;
			}

			selectionBoxSpr.exists = true;
			selectionBoxSpr.updateHitbox();
			mousePos.put();

		}else {
			// Finish selection
			var overlapped:Array<NoteData> = [];
			for (obj in curRenderedNotes) {
				if (FlxG.overlap(selectionBoxSpr, obj))
					overlapped.push(obj.chartData);
			}
			
			if (overlapped.length > 0) {
				var list:NoteSelection;

				if (FlxG.keys.pressed.CONTROL) {
					// Add
					list = selectedNotes.copy();
					for (data in overlapped) {
						if (!list.contains(data))
							list.add(data);
					}
				}
				else if (FlxG.keys.pressed.ALT) {
					// Subtract
					list = selectedNotes.copy();
					for (data in overlapped) list.remove(data);
				}
				else {
					// Replace
					list = new NoteSelection(overlapped);
				}

				new SelectNotesAction(list);
			}

			selectionOrigin.put();
			selectionOrigin = null;
			selectionBoxSpr.exists = false;
		}

		////
		if (!checkCanMouseScroll() || FlxG.mouse.wheel == 0) {
			// do jack
		}
		else if (FlxG.keys.pressed.CONTROL) {
			curZoom += FlxG.mouse.wheel;
			if (curZoom >= zoomList.length)
				curZoom = zoomList.length - 1;
			if (curZoom < 0)
				curZoom = 0;
			updateZoom();
		} 
		else {
			var snap = Conductor.stepCrochet;
			if (options.mouseScrollingQuant) snap *= quantizationMult;
			Conductor.songPosition = snapTime(Conductor.songPosition, snap) - (snap * FlxG.mouse.wheel);

			pauseTracks();
		}
	}

	function openSongWizard() @:privateAccess {		
		////
		var ss = new NewSongState();
		ss.bgColor = FlxColor.fromRGB(0,0,0,240);
		
		ss.onAccept = function() {			
			Song.loadSong(ss.song, "THIS VALUE IS UNUSED FOR NOW");
			_song = ss.chart;
			ss.close();

			//onChartLoaded();
			MusicBeatState.resetState();
		}
		ss.onCancel = function() {
			ss.close();
		}

		openSubState(ss);
	}

	function openSongSelect() {
		var ss = new SongSelectState();
		ss.bgColor = FlxColor.fromRGB(0,0,0,240);
		ss.songs = SongSelectState.getEverySong();
		ss.curSelected = CoolUtil.indexOfSong(ss.songs, PlayState.song);
		if (ss.curSelected == -1) ss.curSelected = 0;
		ss.onSelectChart = function(song:Song, chartId:String) {
			Song.loadSong(song, chartId);
			_song = PlayState.SONG;
			ss.close();

			if (this.songId == song.songId) {
				_session ??= makeSession();
				_session.songPosition = Conductor.songPosition;
				//onChartLoaded();
			}else {
				//MusicBeatState.resetState();
			}
			MusicBeatState.resetState();
		}
		openSubState(ss);
	}

	function updateZoom() {
		zoomTxt.text = 'Zoom: ${zoomList[curZoom] * 100}%';
		doUpdateGridLayer = true;
		doUpdateGridObjects = true;
		doUpdateWaveform = true;
	} 

	function setupGridSprite(sprite:FlxSprite, CellWidth:Int, CellHeight:Int, Width:Int, Height:Int, Alternate:Bool = true, Color1:FlxColor = 0xffe7e6e6, Color2:FlxColor = 0xffd9d5d5):FlxSprite {
		sprite.pixels = FlxGridOverlay.createGrid(CellWidth, CellHeight, Width, Height, Alternate, Color1, Color2);
		sprite.dirty = true;
		return sprite;
	}

	/** The length of the current section, in beats **/
	var currentSectionBeats:Float = 0;
	/** The step at which the current section starts**/
	var currentSectionStartStep:Float = 0;

	/** The time at which the current section starts **/
	var currentSectionStart:Float = 0;
	/** The time at which the current section ends **/
	var currentSectionEnd:Float = 0;

	/** Creates the currently visible sections grid background and their objects (notes, events, waveform) **/
	function reloadGridLayer(updateWaveform:Bool = false) 
	{
		genocideGroup(gridLayer);
		
		////
		var tilesH:Int = 1 + _song.keyCount * 2;
		var totalHeight:Float = 0.0;
		var gridY:Float = 1; // i say right foot creep oo

		var gridColor1 = options.gridColor1;
		var gridColor2 = options.gridColor2;
		
		currentSectionStart = sectionStartTime(0);
		currentSectionEnd = sectionStartTime(1); 

		// previous section grid
		var previousSectionBeats = curSection > 0 ? getSectionBeats(curSection - 1) : 0;
		if (previousSectionBeats > 0) {
			var tilesV:Int = Math.floor(previousSectionBeats * 4 * zoomList[curZoom]); 
			
			prevGridBG = gridLayer.recycle(FlxSprite);
			setupGridSprite(prevGridBG, 1, 1, tilesH, tilesV, gridColor1, gridColor2);
			
			prevGridBG.color = 0xFF999999; // prev section darkness
			prevGridBG.antialiasing = false;
			prevGridBG.scale.set(GRID_SIZE, GRID_SIZE);
			prevGridBG.updateHitbox();
			prevGridBG.y = -prevGridBG.height;

			gridY = prevGridBG.y;
			totalHeight += prevGridBG.height;
		}

		// current section grid
		currentSectionBeats = getSectionBeats(curSection);
		currentSectionStartStep = getSectionStartStep(curSection);
		{
			var gridHeight:Int = Math.floor(currentSectionBeats * 4 * zoomList[curZoom]); 
			
			gridBG = gridLayer.recycle(FlxSprite);
			setupGridSprite(gridBG, 1, 1, tilesH, gridHeight, gridColor1, gridColor2);
			
			gridBG.antialiasing = false;
			gridBG.scale.set(GRID_SIZE, GRID_SIZE);
			gridBG.updateHitbox();

			if (gridY > 0) gridY = 0;

			totalHeight += gridBG.height;
		}
		
		// next section grid
		var nextSectionBeats = (currentSectionEnd > inst.length) ? 0 : (getSectionBeats(curSection + 1) ?? 0);
		if (nextSectionBeats > 0 && currentSectionEnd <= inst.length) {
			var gridHeight:Int = Math.floor(nextSectionBeats * 4 * zoomList[curZoom]); 

			nextGridBG = gridLayer.recycle(FlxSprite);
			setupGridSprite(nextGridBG, 1, 1, tilesH, gridHeight, gridColor1, gridColor2);
			
			nextGridBG.color = 0xFF999999; // next section darkness
			nextGridBG.antialiasing = false;
			nextGridBG.setPosition(gridBG.x, gridBG.y + gridBG.height);
			nextGridBG.scale.set(GRID_SIZE, GRID_SIZE);
			nextGridBG.updateHitbox();

			totalHeight += nextGridBG.height;
		}

		// beat separators
		beatSeparators.killMembers();

		var totalBeats:Float = previousSectionBeats + currentSectionBeats + nextSectionBeats;
		for (i in 1...Math.floor(totalBeats)) {
			var beatsep1:FlxSprite = beatSeparators.recycle();
			if (beatsep1 == null) {
				beatsep1 = CoolUtil.blankSprite(gridBG.width, 4, beatColor);
				beatsep1.alpha = 0.25;
				beatSeparators.add(beatsep1);
			}else {
				beatsep1.scale.x = gridBG.width;
				beatsep1.updateHitbox();
			}
			beatsep1.setPosition(gridBG.x, gridY + (i * GRID_SIZE * 4) * zoomList[curZoom]);
		}
		
		// field separators
		fieldSeparators.killMembers();
		var fields:Int = 2;
		for (i in 0...fields) {
			var gridBlackLine = fieldSeparators.recycle(); 
			if (gridBlackLine == null) {
				gridBlackLine = CoolUtil.blankSprite(2, totalHeight, FlxColor.BLACK);
			}else {
				gridBlackLine.scale.y = totalHeight;
				gridBlackLine.updateHitbox();
			}
			gridBlackLine.x = -1 + gridBG.x + GRID_SIZE + (GRID_SIZE * _song.keyCount * i);
			gridBlackLine.y = gridY;
			fieldSeparators.add(gridBlackLine);
		}

		if (updateWaveform)
			doUpdateWaveform = true;
	}

	public function timeToGridPos(time:Float):Float
	{
		return gridBG.y + GRID_SIZE * zoomList[curZoom] * (Conductor.getStep(time) - currentSectionStartStep);
	}

	public function gridPosToTime(yPos:Float):Float
	{
		// steps since section start
		var posSteps = currentSectionStartStep + (yPos - gridBG.y) / (GRID_SIZE * zoomList[curZoom]);
		var data = Conductor.getBPMFromStep(posSteps);
		return data.songTime + data.stepCrochet * (posSteps - data.stepTime);
	}

	function strumLineUpdateY()
	{
		strumLine.y = timeToGridPos(Conductor.songPosition);
		camPos.y = strumLine.y;
	}

	var wavData:Array<Array<Array<Float>>> = [[[0], [0]], [[0], [0]]];
	var bitchRect:Rectangle = new Rectangle();
	function updateWaveform() 
	{
		#if desktop
		if (waveformTrack == null) {
			waveformSprite.visible = false;
			return;
		}

		var bmpWidth:Int = Std.int(GRID_SIZE * _song.keyCount * 2);
		var bmpHalfWidth:Int = Std.int(bmpWidth * 0.5);
		var bmpHeight:Int = Std.int(gridBG.height);

		var st:Float = currentSectionStart;
		var et:Float = currentSectionEnd;

		waveformSprite.visible = true;
		waveformSprite.x = GRID_SIZE * (1 + _song.keyCount) - bmpHalfWidth;
		waveformSprite.makeGraphic(bmpWidth, bmpHeight, 0, false, 'waveformSprite(${bmpWidth}x${bmpHeight})');

		bitchRect.setTo(0, 0, waveformSprite.pixels.width, waveformSprite.pixels.height);
		waveformSprite.pixels.fillRect(bitchRect, 0);

		wavData[0][0].resize(0);
		wavData[0][1].resize(0);
		wavData[1][0].resize(0);
		wavData[1][1].resize(0);
		wavData = waveformData(
			waveformTrack._sound.__buffer,
			st,
			et,
			1,
			wavData,
			waveformSprite.pixels.height
		);

		// Draws
		var leftLength:Int = FlxMath.maxInt(wavData[0][0].length, wavData[0][1].length);
		var rightLength:Int = FlxMath.maxInt(wavData[1][0].length, wavData[1][1].length);
		var length:Int = FlxMath.maxInt(leftLength, rightLength);

		for (i in 0...length) {
			var lmin = FlxMath.bound((i < wavData[0][0].length ? wavData[0][0][i] : 0) * (bmpWidth / 1.12), -bmpHalfWidth, bmpHalfWidth) * 0.5;
			var lmax = FlxMath.bound((i < wavData[0][1].length ? wavData[0][1][i] : 0) * (bmpWidth / 1.12), -bmpHalfWidth, bmpHalfWidth) * 0.5;

			var rmin = FlxMath.bound((i < wavData[1][0].length ? wavData[1][0][i] : 0) * (bmpWidth / 1.12), -bmpHalfWidth, bmpHalfWidth) * 0.5;
			var rmax = FlxMath.bound((i < wavData[1][1].length ? wavData[1][1][i] : 0) * (bmpWidth / 1.12), -bmpHalfWidth, bmpHalfWidth) * 0.5;

			final scale:Float = 1;
			bitchRect.setTo(
				bmpHalfWidth - (lmin + rmin), 
				i * scale, 
				(lmin + rmin) + (lmax + rmax), 
				scale
			);
			waveformSprite.pixels.fillRect(bitchRect, FlxColor.BLUE);
		}
		#end
	}

	function waveformData(buffer:AudioBuffer, startTime:Float, endTime:Float, multiply:Float = 1, ?array:Array<Array<Array<Float>>>, steps:Float = 1280):Array<Array<Array<Float>>>
	{
		if (array == null) {
			array = [[[0], [0]], [[0], [0]]];
		}
		else {
			array[0][0].resize(1);
			array[0][1].resize(1);
		}

		#if (lime_cffi && !macro)
		if (buffer?.data == null)
			return array;

		var bytes:Bytes = buffer.data.toBytes();

		var khz:Float = (buffer.sampleRate / 1000);
		var channels:Int = buffer.channels;

		var index:Int = Std.int(startTime * khz);

		var samples:Float = (endTime - startTime) * khz;
		var samplesPerRow:Float = samples / steps;
		var samplesPerRowI:Int = Std.int(samplesPerRow);

		var gotIndex:Int = 0;

		var lmin:Float = 0;
		var lmax:Float = 0;

		var rmin:Float = 0;
		var rmax:Float = 0;

		var rows:Float = 0;

		var simpleSample:Bool = true;//samples > 17200;
		var v1:Bool = false;

		while (index < (bytes.length - 1)) {
			if (index >= 0) {
				var byte:Int = bytes.getUInt16(index * channels * 2);

				if (byte > 65535* 0.5) byte -= 65535;

				var sample:Float = (byte / 65535);

				if (sample > 0) {
					if (sample > lmax) lmax = sample;
				} else if (sample < 0) {
					if (sample < lmin) lmin = sample;
				}

				if (channels >= 2) {
					byte = bytes.getUInt16((index * channels * 2) + 2);

					if (byte > 65535* 0.5) byte -= 65535;

					sample = (byte / 65535);

					if (sample > 0) {
						if (sample > rmax) rmax = sample;
					} else if (sample < 0) {
						if (sample < rmin) rmin = sample;
					}
				}
			}

			v1 = samplesPerRowI > 0 ? (index % samplesPerRowI == 0) : false;
			while (simpleSample ? v1 : rows >= samplesPerRow) {
				v1 = false;
				rows -= samplesPerRow;

				gotIndex++;

				var lRMin:Float = Math.abs(lmin) * multiply;
				var lRMax:Float = lmax * multiply;

				var rRMin:Float = Math.abs(rmin) * multiply;
				var rRMax:Float = rmax * multiply;

				inline function push(array:Array<Float>, v:Float):Void {
					if (gotIndex > array.length)
						array.push(v);
					else
						array[gotIndex - 1] += v;
				}

				push(array[0][0], lRMin);
				push(array[0][1], lRMax);

				if (channels >= 2) {
					push(array[1][0], rRMin);
					push(array[1][1], rRMax);
				}
				else {
					push(array[1][0], lRMin);
					push(array[1][1], lRMax);
				}

				lmin = 0;
				lmax = 0;

				rmin = 0;
				rmax = 0;
			}

			index++;
			rows++;
			if(gotIndex > steps) break;
		}
		#end

		return array;
	}

	function changeSection(sec:Int = 0, ?updateMusic:Bool = true):Void
	{
		if (_song.notes[sec] != null) {
			curSection = sec;
			currentSectionStart = sectionStartTime();
			currentSectionEnd = sectionStartTime(1);

			if (updateMusic) {
				pauseTracks();
				Conductor.songPosition = sectionStartTime();
				Conductor.updateSteps();
			}

			onSectionChange();
		}
	}

	function onSectionChange() {
		doUpdateGridLayer = true;
		doUpdateGridObjects = true;
		updateSectionUI();
		eventStepperStrumTime.stepSize = Conductor.stepCrochet;
		stepperStrumTime.stepSize = Conductor.stepCrochet;
		stepperSusLength.stepSize = Conductor.stepCrochet;
	}

	function updateSectionUI():Void
	{
		var sec = _song.notes[curSection];

		stepperBeats.value = getSectionBeats(curSection);
		check_mustHitSection.checked = sec.mustHitSection;
		check_gfSection.checked = sec.gfSection;
		check_altAnim.checked = sec.altAnim;
		check_changeBPM.checked = sec.changeBPM;
		stepperSectionBPM.value = sec.changeBPM ? sec.bpm : Conductor.bpm;

		updateLastSectionLabel();

		updateHeads();
	}

	function updateHeads():Void
	{
		var healthIconP1:String ="bf";
		var healthIconP2:String = "dad";

		var focusIcon = (_song.notes[curSection].mustHitSection ? leftIcon : rightIcon);

		leftIcon.changeIcon(healthIconP1);
		rightIcon.changeIcon(healthIconP2);
		if (_song.notes[curSection].gfSection) focusIcon.changeIcon('gf');

		leftIcon.setGraphicSize(0, 45);
		leftIcon.updateHitbox();
		rightIcon.setGraphicSize(0, 45);
		rightIcon.updateHitbox();

		leftIcon.setPosition(GRID_SIZE * (1 + _song.keyCount * 0.5) - leftIcon.width * 0.5, 5);
		rightIcon.setPosition(GRID_SIZE * (1 + _song.keyCount * 1.5) - rightIcon.width * 0.5, 5);

		SpriteTools.objectCenter(focusArrow, focusIcon, X);
		focusArrow.y = focusIcon.y + focusIcon.height;
	}

	function updateNoteSteps():Void
	{
		if (selectedNotes.length == 0) {
			labelSusLength.text = '';
			labelStrumTime.text = '';
			return;
		}

		var strumTime = selectedNotes.strumTime;
		var strumStep:Float = Conductor.getStep(strumTime);
		var commonSustainLength:Null<Float> = selectedNotes.commonSustainLength;

		////
		var endStep:Float = {
			var endTime:Float = strumTime;
			for (note in selectedNotes) {
				var noteEnd = note.strumTime;
				if (NoteData.isNoteData(note))
					noteEnd += (cast note:NoteData).sustainLength;
				if (noteEnd > endTime)
					endTime = noteEnd;
			}
			(endTime == strumTime) ? strumStep : Conductor.getStep(endTime);
		};

		labelStrumTime.text = 'Strum Time: (Step ${endStep != strumStep ? '$strumStep - $endStep' : '$strumStep'})';

		////
		if (commonSustainLength == 0) {
			labelSusLength.text = 'Sustain Length: (0 Steps)';
		}
		else if (commonSustainLength == null || strumStep != endStep) {
			labelSusLength.text = 'Sustain Length: (---)';
		}
		else {
			var endStep:Float = Conductor.getStep(strumTime + commonSustainLength);
			labelSusLength.text = 'Sustain Length: (${Math.round(endStep - strumStep)} Steps)';
		}
	}

	function updateNoteUI():Void
	{
		labelSelectedNotes.text = '${selectedNotes.length == 0 ? 'No' : Std.string(selectedNotes.length)} notes selected';
		updateNoteSteps();

		if (selectedNotes.length > 0) {
			stepperStrumTime.value = selectedNotes.strumTime;
			if (selectedNotes.commonSustainLength != null)
				stepperSusLength.value = selectedNotes.commonSustainLength;

			var noteType = selectedNotes.noteType;
			var typeIdx = noteType == null ? -1 : noteTypeList.indexOf(noteType);
			if (typeIdx < 0) @:privateAccess {
				noteTypeDropDown._selectedId = "";
				noteTypeDropDown._selectedLabel = "";
				noteTypeDropDown.header.text.text = noteType ?? "---";
			}else {
				noteTypeDropDown.selectedId = Std.string(typeIdx);
			}
		}
	}

	function updateEventsUI():Void
	{
		updateEventSteps();

		if (curSelectedEvent != null) {
			eventStepperStrumTime.value = curSelectedEvent.strumTime;

			selectedEventText.text = 'Selected Event: ' + (subEventIdx + 1) + ' / ' + curSelectedEvent.subEventsData.length;

			var eventData:PsychSubEventData = curSelectedEvent.subEventsData[subEventIdx];

			eventDropDown.selectedLabel = eventNameInput.text = eventData.eventName;
			value1InputText.text = eventData.value1;
			value2InputText.text = eventData.value2;

			var selectedIdx:Int = -1;
			for (i in 0...eventStuff.length){
				if (eventStuff[i][0] == eventData.eventName){
					selectedIdx = i;
					break;
				}
			}

			if (selectedIdx >= 0) {
				eventDropDown.selectedId = Std.string(selectedIdx);
				eventDropDown.header.text.text = eventData.eventName;
				eventDescText.text = eventStuff[selectedIdx][1];
			}
		}else {
			selectedEventText.text = 'No event stack selected';
		}
	}

	function updateEventSteps() {
		if (curSelectedEvent == null) {
			labelStrumTime.text = '';
			return;
		}

		var strumStep:Float = Conductor.getStep(curSelectedEvent.strumTime);
		var strumStep = Std.string(strumStep).substring(0, 16);
		eventLabelStrumTime.text = 'Strum Time: (Step $strumStep)';
	}
	
	inline function fuckFloatingPoints(n:Float):Float // haha decimals
		return CoolMath.snap(n, Conductor.jackLimit);

	inline function formatTime(ms:Float) {
		var mins = '' + Math.floor(ms / 60000);
		var secs = '' + Math.floor((ms % 60000) / 1000);
		return '$mins:${secs.length < 2 ? '0' + secs : secs}';
	}

	/** Calls `destroy()` on every one of `group`'s members and removes them **/
	inline function nukeGroup(group:FlxTypedGroup<Dynamic>)
	{
		for (obj in group.members) obj.destroy();
		group.clear();
	}

	/** Calls `kill()` on every one of `group`'s members and removes them **/
	inline function genocideGroup(group:FlxTypedGroup<Dynamic>)
	{
		for (obj in group.members) obj.kill();
		group.clear();
	}

	var curBPMChangeIndex:Int = 0;

	/** Creates the notes and event sprites from the currently visible sections **/
	function updateGridObjects():Void
	{
		genocideGroup(curRenderedSustains);
		genocideGroup(nextRenderedSustains);
		genocideGroup(prevRenderedSustains);

		(curRenderedNotes).clear();
		(nextRenderedNotes).clear();
		(prevRenderedNotes).clear();

		genocideGroup(curRenderedNoteType);

		// get last bpm
		var daBPM:Float = _song.bpm;
		curBPMChangeIndex = 0;
		for (i in 0...curSection + 1) {
			if (_song.notes[i].changeBPM) {
				daBPM = _song.notes[i].bpm;
				curBPMChangeIndex++;
			}
		}

		if (Conductor.bpm != daBPM) {
			Conductor.changeBPM(daBPM);
			metronomeStepper.value = daBPM;
			metroInterval = (60 / daBPM) * 1000;
		}

		// PREV SECTION
		if(curSection > 0) {
			var prevSection = curSection-1;
			for (i in _song.notes[prevSection].sectionNotes)
			{
				var note:EditorNote = setupNoteData(i, prevSection);
				note.alpha = 0.6;
				prevRenderedNotes.add(note);
				if (note.sustainLength > 0)
				{
					prevRenderedSustains.add(setupSusNote(note));
				}
			}
		}

		// CURRENT SECTION
		for (i in _song.notes[curSection].sectionNotes)
		{
			var note:EditorNote = setupNoteData(i, curSection);
			curRenderedNotes.add(note);
			if (note.sustainLength > 0)
			{
				curRenderedSustains.add(setupSusNote(note));
			}

			if (note.noteType.length > 0) {
				var typeIdx:Int = noteTypeList.indexOf(note.noteType);
				var displayString:String = (typeIdx > 0) ? Std.string(typeIdx) : note.noteType;
				var size = (typeIdx > 0) ? 24 : 16;

				var daText:AttachedFlxText = curRenderedNoteType.recycle(null, AttachedFlxText.new.bind(0, 0, 0, null, 8, true));
				daText.text = displayString;
				daText.fieldWidth = GRID_SIZE + GRID_HALF;
				daText.setFormat(Paths.font("vcr.ttf"), size, FlxColor.WHITE, CENTER);
				daText.setBorderStyle(FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK, 1);
				if (daText.height > daText.fieldWidth) {
					daText.setGraphicSize(daText.width, daText.fieldWidth);
					daText.updateHitbox();
				}
				daText.xAdd = (GRID_SIZE - daText.width) / 2;
				daText.yAdd = (GRID_SIZE - daText.height) / 2;
				curRenderedNoteType.add(daText);
				daText.sprTracker = note;
			}
		}
		// CURRENT EVENTS
		var startThing:Float = fuckFloatingPoints(sectionStartTime());
		var endThing:Float = fuckFloatingPoints(sectionStartTime(1));
		for (i in _song.events)
		{
			var t = fuckFloatingPoints(i.strumTime);
			if (startThing <= t && t < endThing)
			{
				var note:EditorNote = setupEventData(i, curSection);
				curRenderedNotes.add(note);

				var text:String = 'Event: ' + note.eventName + ' (' + Math.floor(note.strumTime) + ' ms)' + '\nValue 1: ' + note.eventVal1 + '\nValue 2: ' + note.eventVal2;
				if(note.eventLength > 1) text = note.eventLength + ' Events:\n' + note.eventName;

				var daText:AttachedFlxText = curRenderedNoteType.recycle(null, AttachedFlxText.new.bind(0, 0, 0, null, 8, true));
				daText.text = text;
				daText.fieldWidth = 400;
				daText.setFormat(Paths.font("vcr.ttf"), 12, FlxColor.WHITE, RIGHT);
				daText.setBorderStyle(FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK, 1);
				daText.xAdd = -410;
				if (note.eventLength > 1) daText.yAdd = 8;
				curRenderedNoteType.add(daText);
				daText.sprTracker = note;

				////trace('test: ${i[0]}, startThing: $startThing, endThing: $endThing');
			}
		}

		// NEXT SECTION
		var nextSection = curSection+1;
		if (curSection < _song.notes.length-1) {
			for (i in _song.notes[nextSection].sectionNotes)
			{
				var note:EditorNote = setupNoteData(i, nextSection);
				note.alpha = 0.6;
				nextRenderedNotes.add(note);
				if (note.sustainLength > 0)
				{
					nextRenderedSustains.add(setupSusNote(note));
				}
			}
		}

		// NEXT EVENTS
		var startThing:Float = endThing;
		var endThing:Float = fuckFloatingPoints(sectionStartTime(2));
		for (i in _song.events)
		{
			var t:Float = fuckFloatingPoints(i.strumTime);
			if(t >= startThing && t < endThing)
			{
				var note:EditorNote = setupEventData(i, nextSection);
				note.alpha = 0.6;
				nextRenderedNotes.add(note);
			}
		}
	}

	function initNoteType(notetype:String) {
		if (notetype.length == 0 || notetypeScripts.exists(notetype))
			return;

		var file:Null<String> = Paths.getHScriptPath('notetypes/$notetype');
		if (file != null) {
			var script = FunkinHScript.fromFile(file);
			notetypeScripts.set(notetype, script);
		}
	}

	function setupNoteData(data:NoteData, sectionNumber:Int):EditorNote {
		var note:EditorNote;

		if (noteObjCache.exists(data)) {
			note = noteObjCache.get(data);

			var changedColumn = false;
			var changedStrumTime = false;

			if (note.realColumn != data.column) {
				note.realColumn = data.column;
				note.column = data.column % _song.keyCount;
				note.fieldIndex = Math.floor(data.column / _song.keyCount);
				changedColumn = true;
			}
			
			if (note.strumTime != data.strumTime) {
				note.strumTime = data.strumTime;
				changedStrumTime = true;
				note.updateQuant();
			}

			if (changedColumn) {
				note.reloadNote();
			} 
			else if (changedStrumTime && note.isQuant) {
				note.updateColours();
			}
			
		}else {	
			var daField:Int = Math.floor(data.column / _song.keyCount);
			note = new EditorNote(data.strumTime, data.column % _song.keyCount, null, daField, (data.sustainLength <= 0 ? TAP : HEAD), true, hudSkin);
			note.chartData = data;
			note.realColumn = data.column;

			noteObjCache.set(data, note);

			note.setGraphicSize(GRID_SIZE, GRID_SIZE);
			note.updateHitbox();
		}
		
		note.sustainLength = data.sustainLength;
		initNoteType(data.noteType);
		note.noteType = data.noteType;

		//note.wasGoodHit = note.beat <= Conductor.curDecBeat;

		note.x = getNoteX(note.realColumn, sectionNumber);
		note.y = getNoteY(note.strumTime, sectionNumber);

		return note;
	}

	inline function getNoteX(column:Int, sectionNumber:Int):Float {
		return (1 + column) * GRID_SIZE;
	}

	inline function getNoteY(strumTime:Float, sectionNumber:Int):Float
		return timeToGridPos(strumTime);

	function setupEventData(i:PsychEventNote, sectionNumber:Int) {
		var note = new EditorNote(i.strumTime, -1, null, -1, 0, true, hudSkin);
		note.realColumn -1;
		note.chartData = i;
		note.usesDefaultColours = false;

		note.loadGraphic(Paths.image('charteditor/eventArrow'));
		note.eventName = getEventName(i.subEventsData);
		note.eventLength = i.subEventsData.length;
		if (i.subEventsData.length < 2)
		{
			note.eventVal1 = i.subEventsData[0].value1;
			note.eventVal2 = i.subEventsData[0].value2;
		}

		//note.wasGoodHit = note.beat <= Conductor.curBeat;

		note.setGraphicSize(GRID_SIZE, GRID_SIZE);
		note.updateHitbox();
				
		note.x = 0; // getNoteX(note.realColumn, sectionNumber);
		note.y = getNoteY(note.strumTime, sectionNumber);
		return note;
	}

	function getEventName(names:Array<Array<String>>):String
	{
		var retStr:String = '';
		var addedOne:Bool = false;
		for (i in 0...names.length)
		{
			if(addedOne) retStr += ', ';
			retStr += names[i][0];
			addedOne = true;
		}
		return retStr;
	}

	var defaultNoteColours:Array<FlxColor> = [0xFFC24B99, 0xFF00FFFF, 0xFF12FA05, 0xFFF9393F, 0xFF69608F];
	var noteColours:Array<FlxColor> = [];
	var showSusTail:Bool = true; // to visualise the head/cap/end of the tail
	// because they looked WAY too short
	
	function setupSusNote(note:EditorNote):Null<FlxSprite> 
	{
		final stepLength = (Conductor.getBPMFromSeconds(note.strumTime).stepCrochet);
		final tailSteps:Float = note.sustainLength / stepLength;
		var height:Float = tailSteps * GRID_SIZE * zoomList[curZoom];
		if (!showSusTail)
			height -= GRID_HALF;

		if (height <= 0)
			return null;

		var color:FlxColor = note.isQuant ? 0xFFFF0000 : noteColours[note.column % noteColours.length];
		color.setHSB(
			((color.hue + note.colorSwap.hue * 360) % 360 + 360) % 360,
			color.saturation * (1.0 + note.colorSwap.saturation),
			color.brightness * (1.0 + note.colorSwap.brightness),
			color.alphaFloat
		);

		var spr:FlxSprite = sustainRecycleBin.recycle(null, CoolUtil.blankSprite.bind(SUS_WIDTH, height, color));
		spr.setPosition(note.x + (GRID_SIZE - SUS_WIDTH) * 0.5, note.y + GRID_HALF);
		spr.scale.set(SUS_WIDTH, height);
		spr.updateHitbox();
		spr.color = color;
		
		return spr;
	}

	private function pushSection(sectionBeats:Float = 4):Void
	{
		var sec:SwagSection = {
			sectionBeats: sectionBeats,
			bpm: _song.bpm,
			changeBPM: false,
			mustHitSection: true,
			gfSection: false,
			sectionNotes: [],
			typeOfSection: 0,
			altAnim: false
		};

		_song.notes.push(sec);
	}
	
	private function insertSection(idx:Int, sectionBeats:Float = 4):Void
	{
		var sec:SwagSection = {
			sectionBeats: sectionBeats,
			bpm: _song.bpm,
			changeBPM: false,
			mustHitSection: true,
			gfSection: false,
			sectionNotes: [],
			typeOfSection: 0,
			altAnim: false
		};

		_song.notes.insert(idx, sec);
	}

	function deleteNote(note:EditorNote):Void
	{
		if (note.column > -1) {
			//Normal Notes
			var currentSection = _song.notes[curSection];
			for (i in currentSection.sectionNotes) {
				if (i != note.chartData) continue;
				new RemoveNoteAction(curSection, cast i);
				break;
			}
		}else {
			//Events
			for (i in _song.events) {
				if (i != note.chartData) continue;
				new RemoveEventNoteAction(i);
				break;
			}
		}

		doUpdateGridObjects = true;
	}

	private function addNote(strumTime:Float, column:Int, ?noteType:String, ?click:Bool):Void
	{
		noteType ??= currentNoteType;
		var heldNotes:Array<NoteData> = switch(click) {
			case true: heldNotesClick;
			case false: heldNotesVortex;
			default: null;
		}

		var noteData = _addNote(curSection, strumTime, column, noteType);
		if (heldNotes != null) heldNotes[column] = noteData;

		if (FlxG.keys.pressed.CONTROL) {
			var mirrorColumn:Int = (column + _song.keyCount) % (_song.keyCount * 2);
			var noteData = _addNote(curSection, strumTime, mirrorColumn, noteType);
			if (heldNotes != null) heldNotes[mirrorColumn] = noteData;
		}

		//trace(noteData + ', ' + strumTime + ', ' + curSection);
	}

	private function _addNote(sectionNumber:Int, strumTime:Float, column:Int, noteType:String) {
		var note = NoteData.fromValues(strumTime, column, 0.0, noteType);
		new AddNoteAction(curSection, note);
		return note;
	}

	private function addEvent(noteStrum:Float) {
		var eventType:String = eventNameInput.text; //eventStuff[Std.parseInt(eventDropDown.selectedId)][0];
		var text1:String = value1InputText.text;
		var text2:String = value2InputText.text;

		var e = PsychEventNote.fromValues(noteStrum, [[eventType, text1, text2]]);
		new AddEventNoteAction(e);
	}

	////
	@:noCompletion var utRay = new Array<ChartingAction>();
	@:noCompletion var utIdx:Int = -1;

	@:noCompletion function pushAction(action:ChartingAction) {
		action.redo(); // doing this first so that in the case it throws an exception it'll basically just not happen
		//trace(action);

		utIdx += 1;
		utRay.resize(utIdx);
		utRay.push(action);
	}

	function redo()
	{
		var nidx = utIdx + 1;
		var action = utRay[nidx]; 
		if (action == null) return;
		action.redo();
		//trace('REDO: $action');
		utIdx = nidx;

		if (action.silent)
			redo();
	}

	function undo()
	{
		if (utIdx <= 0) return;
		var action = utRay[utIdx];
		if (action == null) return;
		action.undo();
		//trace('UNDO: $action');
		utIdx -= 1;

		if (utRay[utIdx]?.silent)
			undo();
	}

	////	
	function clearNotes() {
		for (sec in 0..._song.notes.length)
			_song.notes[sec].sectionNotes.resize(0);
		doUpdateGridObjects = true;
	}

	function clearEvents() {
		_song.events.resize(0);
		doUpdateGridObjects = true;
	}

	function autosaveSong():Void
	{		
		options.autosave = Json.stringify(_song);
		saveOptions();
	}

	function saveOptions() {
		FlxG.save.data.chartingStateOptions = options;
		FlxG.save.flush();
	}

	function loadJson(songId:String):Void
	{
		var song = new FNFSong(songId, Paths.currentPackId);
		var charts:Array<String> = song.getCharts();

		if (charts.length == 0) {
			showPopup('No charts found for $song');
			return;
		}

		var chartId = charts[CoolUtil.updateDifficultyIndex(-1, PlayState.difficultyName, charts)];
		var daJson:SwagSong = song.getSwagSong(chartId);
		trace(song, chartId);

		if (daJson == null){
			showPopup('An error ocurred while loading the JSON file');
		}else{
			PlayState.song = song;
			PlayState.SONG = daJson;
			PlayState.difficultyName = chartId;
			MusicBeatState.resetState();
		}
	}

	function onOpenEventsFile(resource:Bytes) {
		var data:Dynamic = Json.parse(resource.toString());

		var song:SwagSong = Reflect.field(data, "song"); 
		if (song == null)
			return;
	
		var events = ChartData.onLoadEvents(data.song).events;
		if (events == null)
			return;

		_song.events = events;
		doUpdateGridObjects = true;
	}

	function reloadSongJSON()
	{
		showWarning('This action will clear current progress.\n\nProceed?', loadJson.bind(_song.song));
	}

	function loadAutosave()
	{
		var autosaved:Dynamic = options.autosave;
		if (autosaved == null) {
			showPopup("There is no autosaved data");
		}else if (!Std.isOfType(autosaved, String)) {
			showPopup("Invalid autosaved data");
		}else{
			var _song:Dynamic = Json.parse(autosaved);
			showPopup('Load autosave?\n\nThis will clear the current progress.', function() {
				// Ugh
				var _session:ChartingStateSession = Reflect.field(_song, "_chartEditor");
				if (_session.trackVolumes != null && !Std.isOfType(_session.trackVolumes, haxe.ds.StringMap) && Reflect.isObject(_session.trackVolumes))
					_session.trackVolumes = cast CoolUtil.structureToMap(_session.trackVolumes);
	
				MusicBeatState.switchState(new ChartingState(_song));
			});
		}
	}

	function openEventsJSON() {
		final openEvents:Void->Void = FileUtil.showOpenDialog.bind('Open Events', getSongPath('events.json'), ['*.json'], onOpenEventsFile);
		showWarning('This action will clear the current events.\n\nProceed?', openEvents);
	}

	function sortNotesByTime(Obj1:NoteData, Obj2:NoteData):Int
		return FlxSort.byValues(FlxSort.ASCENDING, Obj1.strumTime, Obj2.strumTime);
	
	function sortEventsByTime(Obj1:PsychEventNote, Obj2:PsychEventNote):Int
		return FlxSort.byValues(FlxSort.ASCENDING, Obj1.strumTime, Obj2.strumTime);


	private function encodeChartJson():String {
		if (_song.events != null && _song.events.length > 1) 
			_song.events.sort(sortEventsByTime);
		
		var _song:SwagSong = Reflect.copy(_song);
		Reflect.deleteField(_song, "_chartEditor");
		Reflect.deleteField(_song, "metadata");
		Reflect.deleteField(_song, "_path");
		Reflect.setField(_song, "trollEngine", funkin.data.ChartData.ChartVersion.CURRENT);
		return Json.stringify({"song": _song}, "\t");
	}

	private function getChartFileName():String {
		if (Reflect.hasField(_song, "_path"))
			return Path.withoutDirectory(Reflect.field(_song, "_path"));
		else
			return _song.song + ".json";
	}

	function saveChartFile()
	{		
		var fileName:String = getChartFileName();
		var data:String = encodeChartJson();
		if (data != null && data.length > 0) {
			FileUtil.showSaveDialog(data.trim(), "Save Chart", getSongPath(fileName), ["JSON file", "*.json"], onSaveComplete, onSaveCancel);
		}
	}

	function saveEventsFile() {
		if (_song.events != null && _song.events.length > 1)
			_song.events.sort(sortEventsByTime);

		var json = {"song": {"events": _song.events}}
		var data:String = Json.stringify(json, "\t");
		FileUtil.showSaveDialog(data, 'Save Events', getSongPath('events.json'), ["JSON file", '*.json']);
	}

	function saveSongZIP() {
		var zip = new funkin.data.FuckingZip();
		zip.addString(encodeChartJson(), getChartFileName());
		zip.addString(Json.stringify(_song.metadata), 'metadata.json');

		for (name in soundTracksMap.keys()) {
			name += "." + Paths.SOUND_EXT;
			var p = getSongPath(name);
			var b = Paths.getBytes(p);
			if (b != null) zip.addBytes(b, name);
		}

		FileUtil.showSaveDialog(zip.finalize(), "Save File", getSongPath(_song.song + ".zip"), ["ZIP File", "*.zip"]);
	}

	function onSaveComplete(_):Void
	{
		FlxG.log.notice("Successfully saved LEVEL DATA.");
	}

	/**
	 * Called when the save file dialog is cancelled.
	 */
	function onSaveCancel():Void
	{
		FlxG.log.notice("Save file dialog cancelled.");
	}

	inline function getSectionBeats(section:Int):Null<Float>
		return _song.notes[section]?.sectionBeats;

	override function destroy() {
		for (script in notetypeScripts) {
			if (script == null) continue;
			script.call("onDestroy");
			script.stop();
		}
		notetypeScripts.clear();
		
		for (script in hudSkinMap) {
			if (script == null) continue;
			script.call("onDestroy");
			script.stop();
		}
		hudSkinMap.clear();

		saveOptions();
		
		if (_session != null) {
			_session.curSection = curSection;
			_session.songPosition = Conductor.songPosition;
			_session.trackVolumes.clear();
			for (id => snd in soundTracksMap) {
				if (snd != null)
					_session.trackVolumes.set(id, snd.volume);
			}
		}
		super.destroy();
	}

	//// 
	// TODO: get rid of all this lollll	

	static inline function newFlxUIButton(X:Float = 0, Y:Float = 0, ?Label:String, ?OnClick:Void->Void, ?LoadDefaultGraphics:Bool = true, ?LoadBlank:Bool = false, ?Color:FlxColor = FlxColor.WHITE)
	{
		var btn = new FlxUIButton(X, Y, Label, OnClick, LoadDefaultGraphics, LoadBlank, Color);
		btn.label.color = FlxColor.WHITE;
		return btn;
	}

	static inline function newFlxUINumericStepper(
			X:Float = 0, Y:Float = 0, 
			StepSize:Float = 1, DefaultValue:Float = 0, Min:Float = -999, Max:Float = 999, Decimals:Int = 0,
			Stack:Int = FlxUINumericStepper.STACK_HORIZONTAL, 
			?TextField:FlxText, ?ButtonPlus:FlxUITypedButton<FlxSprite>, ?ButtonMinus:FlxUITypedButton<FlxSprite>,
			IsPercent:Bool = false
	) 
	@:privateAccess {
		var stepper = new CustomFlxUINumericStepper(X, Y, StepSize, DefaultValue, Min, Max, Decimals, Stack, TextField, ButtonPlus, ButtonMinus, IsPercent);
		return stepper;
	}

	static inline function newFlxUIInputText(X:Float = 0, Y:Float = 0, Width:Int = 150, ?Text:String, size:Int = 8, TextColor:Int = FlxColor.BLACK,
			BackgroundColor:Int = FlxColor.WHITE, EmbeddedFont:Bool = true) {
		var fit = new CustomFlxUIInputText(X, Y, Width, Text, size, TextColor, BackgroundColor, EmbeddedFont);
		return fit;
	}

	static inline function newFlxUIDropDownMenu(X:Float = 0, Y:Float = 0, DataList:Array<StrNameLabel>, ?Callback:String->Void, ?Header:FlxUIDropDownHeader,
			?DropPanel:FlxUI9SliceSprite, ?ButtonList:Array<FlxUIButton>, ?UIControlCallback:Bool->FlxUIDropDownMenu->Void) {
		var ddm = new CustomFlxUIDropDownMenu(X, Y, DataList, Callback, Header, DropPanel, ButtonList, UIControlCallback);
		return ddm;
	}

	////
	function set_curSelectedEvent(v) {
		colorSine = 0.0;
		return curSelectedEvent = v;
	}
}

private class EditorNote extends Note {
	public var chartData:Dynamic = null;
	public var editorHitBeat:Float = 0;

	// I don't just use chartData.column because of events, they take column -1
	public var realColumn:Int;
}

private abstract NoteSelection(Array<ChartObject>) to Array<ChartObject> {
	public var array(get, never):Array<ChartObject>;
	
	public var length(get, never):Int;

	/**
		Earliest strum time between selected notes.
		Setting this will move all selected notes by the given amount of time, relative to their current position.
	**/
	public var strumTime(get, set):Float;

	/**
		Latest strum time between selected notes.
	**/
	public var lastStrumTime(get, set):Float;

	/** 
		Sustain length shared by all selected notes.  
		If the selected notes don't have the same sustain length, this will be null.
	**/
	public var commonSustainLength(get, never):Null<Float>;

	/** 
		Common note type between selected notes.  
		If the selected notes dont have a note type in common, this will be null.  
	**/
	public var noteType(get, never):Null<String>;

	#if true
	public function new(?arr:Array<ChartObject>) {
		this = arr ?? [];
		sort();
	}

	public inline function add(note:ChartObject) {
		var i:Int = 0;
		while (i < this.length && this[i].strumTime < note.strumTime) i++;
		this.insert(i, note);
	}

	public inline function applyOffset(timeOffset:Float)
		for (note in this)
			note.strumTime += timeOffset;

	public inline function remove(note:ChartObject)
		this.remove(note);

	public inline function contains(note:ChartObject):Bool
		return this.indexOf(note) >= 0;

	public inline function copy():NoteSelection
		return cast this.copy();

	public inline function iterator()
		return this.iterator();

	public inline function sort()
		this.sort(_sort);
	#end

	#if true
	inline function get_array():Array<ChartObject>
		return this;

	inline function get_length():Int
		return this.length;

	inline function get_strumTime():Float
		return this[0].strumTime; // ARRAY SHOULD BE SORTED BY TIME

	inline function set_strumTime(v:Float):Float {
		applyOffset(v - strumTime);
		return v;
	}

	inline function get_lastStrumTime():Float
		return this[this.length - 1].strumTime; // ARRAY SHOULD BE SORTED BY TIME

	inline function set_lastStrumTime(v:Float):Float {
		applyOffset(v - lastStrumTime);
		return v;	
	}

	inline function get_commonSustainLength():Null<Float> {
		var startIdx = -1;
		var common:Null<Float> = null;

		for (i => obj in this) {
			if (NoteData.isNoteData(obj)) {
				var obj:NoteData = cast obj;
				startIdx = i;
				common = obj.sustainLength;
				break;	
			}
		}

		if (startIdx != -1) {
			for (i in startIdx...this.length) {
				var note:NoteData = cast this[i];
				if (NoteData.isNoteData(note) && note.sustainLength != common) {
					common = null;
					break;
				}
			}
		}

		return common;
	}

	inline function get_noteType():Null<String> {
		var startIdx = -1;
		var common:Null<String> = null;

		for (i => obj in this) {
			if (NoteData.isNoteData(obj)) {
				var obj:NoteData = cast obj;
				startIdx = i;
				common = obj.noteType;
				break;	
			}
		}

		if (startIdx != -1) {
			for (i in startIdx...this.length) {
				var note:NoteData = cast this[i];
				if (NoteData.isNoteData(note) && note.noteType != common) {
					common = null;
					break;
				}
			}
		}

		return common;
	}
	#end

	////
	function _sort(a:ChartObject, b:ChartObject):Int
		return FlxSort.byValues(FlxSort.ASCENDING, a.strumTime, b.strumTime);
}

private class TBOptionData {
	public final label:String;
	public final func:Void -> Void;
	inline public function new(label:String, ?func:Void -> Void) {
		this.label = label;
		this.func = func;
	}
}

private class TopBarOptions extends FlxTypedGroup<FlxBasic> {
	var mainButtons = new FlxTypedGroup<FlxButton>();
	var buttonGroups = new FlxTypedGroup<FlxTypedGroup<FlxButton>>();

	var curOpen:Int = -1;

	public function new() {
		super();

		var btnData:Array<{label:String, options:Array<TBOptionData>}> = [
			{label: 'File', options: [
				new TBOptionData('New Song', editor.openSongWizard), 
				new TBOptionData('Open Song', editor.openSongSelect), 
				//new TBOptionData('Autosaves'), 
				new TBOptionData('Load Autosave', editor.loadAutosave), 
				new TBOptionData('Reload JSON', editor.reloadSongJSON), 
				new TBOptionData('Save Chart', editor.saveChartFile), 
				new TBOptionData('Export as ZIP', editor.saveSongZIP), 
				new TBOptionData('Open Events', editor.openEventsJSON), 
				new TBOptionData('Save Events', editor.saveEventsFile), 
				new TBOptionData('Exit Editor')
			]},
			{label: 'Edit', options: [
				new TBOptionData('Fix Notes', editor.showWarning.bind('This action will fix notes that are outside of their corresponding section.\n\nProceed?', editor.fixOOBNotes)), 
				new TBOptionData('Clear Notes', editor.showWarning.bind('Clear notes?\n\nThis action cannot be undone.', editor.clearNotes)), 
				new TBOptionData('Clear Events', editor.showWarning.bind('Clear events?\n\nThis action cannot be undone.', editor.clearEvents))
			]},
		];

		add(mainButtons);
		add(buttonGroups);

		for (i => data in btnData) {
			var mainButton = new FlxButton(data.label);
			mainButton.setPosition(5 + (80 + 5) * i, 5);
			mainButton.onUp.callback = openGroup.bind(i); 
			mainButton.ID = i;
			mainButton.scrollFactor.set();
			mainButtons.add(mainButton);
			
			var grp = new FlxTypedGroup<FlxButton>();
			grp.exists = false;
			buttonGroups.add(grp);
			
			for (i => optionData in data.options) {
				var button = new FlxButton(optionData.label);
				button.setPosition(mainButton.x, mainButton.y + (i + 1) * 20);
				//button.onUp.callback = onSelect.bind(data.label, label);
				button.onUp.callback = optionData.func;
				button.ID = i;
				button.scrollFactor.set();
				grp.add(button);	
			}
		}
	}

	var _ignoreClosing = false;
	override function update(elapsed:Float) {
		super.update(elapsed);
		if (FlxG.mouse.justReleased && curOpen != -1 && !_ignoreClosing)
			openGroup(-1);
		_ignoreClosing = false;
	}

	public function openGroup(index:Int = -1) {
		for (i => grp in buttonGroups) {
			grp.exists = i == index && i != curOpen;
		}
		curOpen = (curOpen != index) ? index : -1;
		_ignoreClosing = true;
	}

	public function onSelect(group:String, option:String) {
		trace(group, option);
	}
}

private class HistoryDisplay extends FlxSpriteGroup {
	public var uaWidth = 250;
	public var uaHeight = 16;

	public var curIdx:Int = -1;
	public var scrollIdx:Int = 0;

	public var windowBorder:FlxSprite;
	public var titleBar:FlxSprite;
	public var titleTxt:FlxText;

	public var bgs:Array<FlxSprite> = [];
	public var txts:Array<FlxText> = [];

	public function new(x:Float = 0, y:Float = 0, displayLength:Int = 10) {
		super(x, y);
		scrollFactor.set();

		////
		windowBorder = new FlxSprite();
		add(windowBorder);

		titleBar = CoolUtil.blankSprite(uaWidth, 20, 0xFF1B2127);
		titleBar.scrollFactor.set();
		titleBar.y = -20;
		add(titleBar);
			
		titleTxt = new FlxText(2, titleBar.y + titleBar.height / 2, 0, 'History');
		titleTxt.scrollFactor.set();
		titleTxt.y -= titleTxt.height / 2;
		add(titleTxt);

		////
		var text_hPadding = 5;

		for (i in 0...displayLength) {
			var bg = CoolUtil.blankSprite(uaWidth, uaHeight, 0xFF383A46);
			bg.scrollFactor.set();
			bg.y = i * uaHeight;
			bgs[i] = bg;
			add(bg);

			var txt = new FlxText(
				text_hPadding, 
				bg.y, 
				(uaWidth - text_hPadding - text_hPadding),
				"", 
				8
			);

			txt.y += (uaHeight - txt.height) / 2;
			txt.scrollFactor.set();
			txt.wordWrap = false;
			txts[i] = txt;
			add(txt);
		}

		windowBorder.x = -1;
		windowBorder.y = -21;
		windowBorder.frame = Paths.whitePixel;
		windowBorder.color = FlxColor.BLACK;
		windowBorder.scale.set(uaWidth + 2, uaHeight * displayLength + 20 + 2);
		windowBorder.updateHitbox();
	}

	public function updateDisplay() {
		final utRay = ChartingState.instance.utRay;
		final indices:Array<Int> = [];

		for (i => action in utRay) {
			if (action?.silent == false)
				indices.push(i);
		}

		var half = Math.floor(txts.length / 2);
		var offi = (indices.length - curIdx);
		var offi2 = FlxMath.maxInt(0, offi - half);
		var scrollIdx = scrollIdx + offi2;

		for (i in 1...txts.length + 1) {
			var actionIdx = indices.length - i - scrollIdx;
			var action:ChartingAction;
			
			if (actionIdx >= 0 && actionIdx < indices.length) {
				actionIdx = indices[actionIdx];
				action = utRay[actionIdx];
			}else {
				action = null;
				actionIdx = -1;
			}

			var txtIdx = txts.length - i;
			var txt = (txtIdx < 0) ? null : txts[txtIdx];
			if (txt == null) continue;

			var bg = bgs[txtIdx];
			var action_reverted = actionIdx > curIdx;

			if (action == null) bg.color = 0xFF383A46; // none
			else if (actionIdx == curIdx) bg.color = 0xFF195BA0; // is current
			else if (action_reverted) bg.color = 0xFF8C8C8C; // was reverted
			else bg.color = 0xFF383A46; // is past

			txt.color = action_reverted ? 0xFF000000 : 0xFFFFFFFF;
			txt.text = (action == null) ? " " : Std.string(action);
			txt.ID = actionIdx;
		}
	}

	override function update(elapsed:Float) {
		var scrollChange:Int = FlxG.mouse.overlaps(this) ? FlxG.mouse.wheel : 0;

		if (FlxG.keys.justPressed.V)
			scrollChange--;
		
		if (FlxG.keys.justPressed.N)
			scrollChange++;
		
		if (scrollChange != 0) {
			scrollIdx += scrollChange;
			updateDisplay();
		}

		if (curIdx != ChartingState.instance.utIdx) {
			curIdx = ChartingState.instance.utIdx;
			scrollIdx = 0;
			updateDisplay();
		}

		if (FlxG.mouse.justPressed) {
			for (txt in txts) {
				if (!FlxG.mouse.overlaps(txt))
					continue;
				var actionIdx = txt.ID;
				if (actionIdx == -1 || actionIdx == curIdx)
					break;
				else if (actionIdx < curIdx)
					while (ChartingState.instance.utIdx != actionIdx)
						ChartingState.instance.undo();
				else
					while (ChartingState.instance.utIdx != actionIdx)
						ChartingState.instance.redo();
				break;
			}
		}

		windowBorder.update(elapsed);
		titleBar.update(elapsed);
		titleTxt.update(elapsed);
		for (obj in bgs) obj.update(elapsed);
		for (obj in txts) obj.update(elapsed);
	}

	override function draw() {
		windowBorder.draw();
		titleBar.draw();
		titleTxt.draw();
		for (obj in bgs) obj.draw();
		for (obj in txts) obj.draw();
	}

	override function set_x(Value:Float):Float {
		if (x != Value)
			transformChildren(xTransform, Value - x);// offset
		return x = Value;
	}

	override function set_y(Value:Float):Float {
		if (y != Value)
			transformChildren(yTransform, Value - y);// offset
		return y = Value;
	}

	override function set_exists(v:Bool):Bool
		return exists = v;
}

private class ChangeMustHitSectionAction extends ChartingAction {
	public var sectionNumber:Int;
	public var adjustNotes:Bool;
	
	public function new(sectionNumber:Int, adjustNotes:Bool = true) {
		this.sectionNumber = sectionNumber;
		this.adjustNotes = adjustNotes;
		super();
	}

	public function redo() {
		var section = getSection(sectionNumber);
		section.mustHitSection = !section.mustHitSection;

		if (adjustNotes) {
			for (note in section.sectionNotes)
				note.column = (note.column + _song.keyCount) % (_song.keyCount * 2);
		}

		instance.check_mustHitSection.checked = section.mustHitSection;
		instance.doUpdateGridObjects = true;
		instance.updateHeads();
	}

	public function undo() {
		redo();
	}
}

private class ChangeSustainAction extends NoteAction {
	public var change:Float;

	public function new(noteData:ChartObject, value:Float, isAbs:Bool = false) {
		if (!NoteData.isNoteData(noteData))
			return;

		var noteData:NoteData = cast noteData;
		this.noteData = noteData;
		this.change = isAbs ? value - noteData.sustainLength : value;
		if (this.change < 0)
			this.change = Math.max(change, -noteData.sustainLength);

		super();
	}

	public function redo() {
		noteData.sustainLength += change;
		instance.doUpdateGridObjects = true;
		instance.doUpdateNoteUI = true;
	}

	public function undo() {
		noteData.sustainLength -= change;
		instance.doUpdateGridObjects = true;
		instance.doUpdateNoteUI = true;
	}

	public function toString() {
		return 'Change Sustain (${Math.floor(change)})';
	}
}

private class SeparateSubEventAction extends AddEventNoteAction {
	var subEventIdx:Int;
	var ogEventData:PsychEventNote;

	public function new(eventData:PsychEventNote, subEventIdx:Int) {
		this.ogEventData = eventData;
		this.subEventIdx = subEventIdx;
		super(null);
	}

	override function redo() {
		var subEvents = ogEventData.subEventsData.splice(subEventIdx, 1);

		this.eventData = PsychEventNote.fromValues(ogEventData.strumTime, subEvents);
		this.newSelected.array[0] = eventData;

		super.redo();
	}

	override function undo() {
		//super.undo();

		_song.events.remove(eventData);

		if (instance.curSelectedEvent == eventData) {
			instance.subEventIdx = 0;
			instance.curSelectedEvent = null;
			instance.changeEventSelected();
		}

		ogEventData.subEventsData.insert(subEventIdx, eventData.subEventsData[0]);
		instance.doUpdateGridObjects = true;
	}

	override function toString() {
		return 'Separate Sub-Event ${eventData.strumTime}';
	}
}

private class MoveSubEventAction extends ChartingAction {
	var eventData:PsychEventNote;
	var subEventIdx:Int;
	var swapIdx:Int;

	public function new(eventData:PsychEventNote, subEventIdx:Int, direction:Int) {
		this.eventData = eventData;
		this.subEventIdx = subEventIdx;
		this.swapIdx = CoolUtil.updateIndex(subEventIdx, direction, eventData.subEventsData.length);

		super();
	}

	public function redo() {
		var temp = eventData.subEventsData[subEventIdx];
		eventData.subEventsData[subEventIdx] = eventData.subEventsData[swapIdx];
		eventData.subEventsData[swapIdx] = temp;

		instance.changeEventSelected(swapIdx, true);
		instance.doUpdateGridObjects = true;
	}

	public function undo() {
		var temp = eventData.subEventsData[subEventIdx];
		eventData.subEventsData[subEventIdx] = eventData.subEventsData[swapIdx];
		eventData.subEventsData[swapIdx] = temp;

		instance.changeEventSelected(subEventIdx, true);
		instance.doUpdateGridObjects = true;
	}

	public function toString() {
		return 'Move Sub-Event (${eventData.strumTime} ${swapIdx - subEventIdx})';
	}
}

private class RemoveSubEventAction extends RemoveEventNoteAction {
	//var eventData:PsychEventNote;
	var subEventData:PsychSubEventData;
	var subEventIdx:Int;

	public function new(eventData:PsychEventNote, subEventIdx:Int) {
		this.subEventIdx = subEventIdx;
		this.subEventData = eventData.subEventsData[subEventIdx];

		if (subEventData == null)
			throw 'Sub-Event data cannot be null for RemoveSubEventAction (Index was $subEventIdx)';

		super(eventData);		
	}

	override function redo() {
		eventData.subEventsData.remove(subEventData);
		
		if (eventData.subEventsData.length == 0)
			super.redo();
		else {
			instance.changeEventSelected(-1);
			instance.doUpdateGridObjects = true;
		}
	}

	override function undo() {
		if (eventData.subEventsData.length == 0) {
			eventData.subEventsData.push(subEventData);
			super.undo();
		}else {
			eventData.subEventsData.insert(subEventIdx, subEventData);
			instance.changeEventSelected(subEventIdx, true);
			instance.doUpdateGridObjects = true;
		}
	}

	override function toString() {
		return 'Remove Sub-Event (${eventData.strumTime}, $subEventIdx)';
	}
}

private class AddNewSubEventAction extends ChartingAction {
	var eventData:PsychEventNote;
	var subEventIdx:Int;
	var subEventData:PsychSubEventData;

	public function new(eventData:PsychEventNote, index:Int = -1) {
		if (eventData == null)
			throw 'Event data cannot be null for AddNewSubEventAction';
		
		this.eventData = eventData;
		this.subEventIdx = index < 0 ? eventData.subEventsData.length : index;
		this.subEventData = ['', '', ''];

		super();
	}

	public function redo() {
		eventData.subEventsData.insert(subEventIdx, subEventData);
		instance.changeEventSelected(subEventIdx, true);
		instance.doUpdateGridObjects = true;
	}

	public function undo() {
		eventData.subEventsData.remove(subEventData);
		instance.doUpdateGridObjects = true;
	}

	public function toString() {
		return 'Add new Sub-Event (${eventData.strumTime}, $subEventIdx)';
	}
}

private class RemoveEventNoteAction extends ChartingAction {
	var eventData:PsychEventNote;

	public function new(eventData:PsychEventNote) {
		this.eventData = eventData;
		super();
	}

	public function redo() {
		_song.events.remove(eventData);
		instance.doUpdateGridObjects = true;

		if (instance.curSelectedEvent == eventData) {
			instance.subEventIdx = 0;
			instance.curSelectedEvent = null;
			instance.changeEventSelected();
		}
	}
	
	public function undo() {
		_song.events.push(eventData);
		instance.doUpdateGridObjects = true;

		instance.subEventIdx = 0;
		instance.curSelectedEvent = eventData;
		instance.changeEventSelected();
	}

	public function toString() {
		return 'Remove Event (${Math.floor(eventData.strumTime)})';
	}
}

private class AddEventNoteAction extends ChartingAction {
	var eventData:PsychEventNote;

	////
	var previousSelected:NoteSelection;
	var newSelected:NoteSelection;

	public function new(eventData:PsychEventNote) {
		this.eventData = eventData;
		////
		this.newSelected = new NoteSelection(cast [eventData]);
		this.previousSelected = instance.selectedNotes;
		////
		super();
	}

	public function redo() {
		_song.events.push(eventData);
		instance.doUpdateGridObjects = true;

		instance.subEventIdx = 0;
		instance.curSelectedEvent = eventData;
		instance.changeEventSelected();

		////
		instance.selectedNotes = newSelected;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;
	}

	public function undo() {
		_song.events.remove(eventData);
		instance.doUpdateGridObjects = true;

		if (instance.curSelectedEvent == eventData) {
			instance.subEventIdx = 0;
			instance.curSelectedEvent = null;
			instance.changeEventSelected();
		}

		////
		instance.selectedNotes = previousSelected;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;
	}

	public function toString() {
		return 'Add Event (${Math.floor(eventData.strumTime)})';
	}
}

private class SelectNoteAction extends NoteAction {
	public var prevNoteType:String;

	public function new(noteData:NoteData) {
		if (instance.selectedNotes.contains(noteData))
			return;

		this.noteData = noteData;
		this.prevNoteType = instance.currentNoteType;
		super();
	}

	public function redo() {
		instance.selectedNotes.add(noteData);
		instance.currentNoteType = noteData.noteType;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;
	}

	public function undo() {
		instance.selectedNotes.remove(noteData);
		instance.currentNoteType = prevNoteType;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;
	}

	public function toString() {
		return 'Select Note (${noteData.column}, ${Std.int(noteData.strumTime)})';
	}
}

private class SelectNotesAction extends ChartingAction {
	public var list:NoteSelection;
	public var prevSelected:NoteSelection;
	public var prevNoteType:String;

	public function new(list:Array<ChartObject>) {
		// if selecting notes, or deselecting notes
		if (list.length > 0 || instance.selectedNotes.length > 0) {
			this.list = new NoteSelection(list);
			this.prevSelected = instance.selectedNotes;
			this.prevNoteType = instance.currentNoteType;
			super();
		}
	}

	public function redo() {
		instance.selectedNotes = list;
		instance.currentNoteType = list.noteType;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;
	}

	public function undo() {
		instance.selectedNotes = prevSelected;
		instance.currentNoteType = prevNoteType;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;
	}

	public function toString() {
		return if (list.length > 0)
			'Select ${list.length} Notes';
		else
			'Deselect Notes';
	}
}

private class RemoveNoteAction extends NoteAction {
	public var sectionNumber:Int;
	public var wasSelected:Bool;

	public function new(sectionNumber:Int, noteData:NoteData) {
		this.noteData = noteData;
		this.sectionNumber = sectionNumber;
		this.wasSelected = instance.selectedNotes.contains(noteData);
		super();
	}
		
	public function redo() {
		getSection(sectionNumber).sectionNotes.remove(noteData);
		if (wasSelected) instance.selectedNotes.remove(noteData);
		instance.noteObjCache.remove(noteData); // should i do this lol
		
		instance.doUpdateGridObjects = true;
		instance.doUpdateNoteUI = true; // selected notes were changed
	}

	public function undo() {
		getSection(sectionNumber).sectionNotes.push(noteData);
		if (wasSelected) instance.selectedNotes.add(noteData);
		//instance.noteObjCache.set(noteData); // will be created again, so no need

		instance.doUpdateGridObjects = true;
		instance.doUpdateNoteUI = true;
	}

	public function toString() {
		return 'Remove Note (${noteData.column}, ${Math.floor(noteData.strumTime)})';
	}
}

private class AddNoteAction extends NoteAction {
	public var sectionNumber:Int;

	var newSelected:NoteSelection;
	var previousNoteType:String;
	var previousSelected:NoteSelection;

	public function new(sectionNumber:Int, noteData:NoteData)
	{
		this.noteData = noteData;
		this.sectionNumber = sectionNumber;
		this.newSelected = new NoteSelection([noteData]);
		this.previousSelected = instance.selectedNotes;
		super();
	}
	
	public function redo() {
		getSection(sectionNumber).sectionNotes.push(noteData);
		
		instance.selectedNotes = newSelected;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;

		instance.doUpdateGridObjects = true;
	}

	public function undo() {
		getSection(sectionNumber).sectionNotes.remove(noteData);
		
		instance.selectedNotes = previousSelected;
		instance.colorSine = 0.0;
		instance.doUpdateNoteUI = true;

		instance.doUpdateGridObjects = true;
	}

	public function toString() {
		return 'Add Note (${noteData.column}, ${Math.floor(noteData.strumTime)})';
	}
}

private class ChangeNoteTypeAction extends NoteAction {
	public var newType:String;
	public var prevType:String;

	public function new(noteData:ChartObject, newType:String) {
		if (!NoteData.isNoteData(noteData))
			return;

		var noteData:NoteData = cast noteData;
		this.noteData = noteData;
		this.newType = newType;
		this.prevType = noteData.noteType;
		super();
	}

	static function setObjNoteType(noteData:NoteData, newType:String) {
		/* 
			until note data, note types and sprites are 3 properly separate things-
			recreating notes will be the only way to accurately revert the changes between note types.
			Well, in the editor the only important property is the texture, but still!!!
		*/
		#if false
		var obj = editor.noteObjCache.get(noteData);
		if (obj != null) {
			editor.initNoteType(newType);
			obj.noteType = newType;	
		}
		#else
		var obj = editor.noteObjCache.get(noteData);
		if (obj != null) {
			editor.noteObjCache.remove(noteData);
			obj.destroy();
			editor.doUpdateGridObjects = true;
		}
		#end
	}

	public function redo() {
		noteData.noteType = newType;
		setObjNoteType(noteData, newType);
	}

	public function undo() {
		noteData.noteType = prevType;
		setObjNoteType(noteData, prevType);
	}

	public function toString() {
		return 'Change Note Type (${noteData.column}, ${Math.floor(noteData.strumTime)}) from "$prevType" to "$newType"';
	}
}

private abstract class NoteAction extends ChartingAction {
	var noteData:NoteData;
}

private class SetPropertyAction<T:Any> extends ChartingAction {
	var object:Dynamic;
	var fieldName:String;
	var newValue:T;
	var prevValue:T;

	public function new(object:Dynamic, fieldName:String, newValue:T) {
		this.object = object;
		this.fieldName = fieldName;
		this.newValue = newValue;
		this.prevValue = Reflect.field(object, fieldName);
		super();
	}

	public function redo() {
		Reflect.setField(object, fieldName, newValue);
	}

	public function undo() {
		Reflect.setField(object, fieldName, prevValue);
	}
}

private class DynamicAction extends ChartingAction {
	var doFunc:Void->Void;
	var undoFunc:Void->Void;
	var description:String;

	public function new(doFunc:Void->Void, undoFunc:Void->Void, description:String = "Dynamic Action") {
		this.doFunc = doFunc;
		this.undoFunc = undoFunc;
		this.description = description;
		super();
	}

	public function redo() {
		doFunc();
	}

	public function undo() {
		undoFunc();
	}

	public function toString() {
		return description;
	}
}

/**
	Groups an Array of Actions into one visible Action for the user.
**/
private class GroupAction extends ChartingAction {
	final name:String;
	
	public function new(name:String, actions:Array<ChartingAction>) {
		if (actions.length > 1) {
			this.name = name;
			for (action in actions)
				action.silent = true;
			super();
		}
	}

	// This Action only serves as an eof type of thing lol
	public function redo() {}
	public function undo() {}

	public function toString()
		return name;
}

private class NonAction extends ChartingAction {
	var description:String;
	
	public function new(description:String) {
		this.description = description;
		super();
	}

	public function undo() {}
	public function redo() {}
	public function toString()
		return description;
}

private abstract class ChartingAction
{
	/** 
		Actions with `silent` set to `true` won't show up on the history display.  
		Silent Actions shouldn't be the last done action, if the action after it is undone, this action will be undone too.
		Similiarly, redoing a silent Action will also redo the Action after it.
	**/
	public var silent:Bool = false;
	
	/** Apply the effects of this action **/
	abstract public function redo():Void;

	/** Revert the effects of this action **/
	abstract public function undo():Void;

	public function new()
		instance.pushAction(this);

	////
	public var instance(get, never):ChartingState; 
	@:noCompletion inline function get_instance():ChartingState
		return ChartingState.instance;

	public var _song(get, never):SwagSong; 
	@:noCompletion inline function get__song():SwagSong
		return instance._song;

	inline function getSection(idx:Int):SwagSection
		return _song.notes[idx];
}
