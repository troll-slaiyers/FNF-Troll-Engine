package funkin.states.editors;

import flixel.addons.ui.StrNameLabel;
import funkin.data.content.PackManager;
import funkin.objects.ui.CustomFlxUI.CustomFlxUIDropDownMenu;
import funkin.data.ChartData;
import lime.app.Application;
import funkin.data.ChartData.SwagSong;
import funkin.states.base.Prompt;
import sys.FileSystem;
import lime.system.System;
import funkin.data.ChartingSong;
import haxe.io.Path;
import flixel.text.FlxText;
import funkin.util.FileUtil;
import flixel.ui.FlxButton;

class NewSongState extends MusicBeatSubstate {
	public var packId:String = "";
	public var instTrackPaths:Array<String> = [];
	public var playerTrackPaths:Array<String> = [];
	public var opponentTrackPaths:Array<String> = [];

	// used to trim song paths
	public var cwd:String = Path.normalize(Sys.getCwd());

	public var song:ChartingSong = null;
	public var chart:SwagSong = null;

	var instTrackButton:FlxButton;
	var playerTrackButton:FlxButton;
	var opponentTrackButton:FlxButton;

	var noFileString = "No files selected";
	var instTracksText:FlxText;
	var playerTracksText:FlxText;
	var opponentTracksText:FlxText;

	var mouseX:Float;
	var mouseY:Float;

	function formatPaths(p:Array<String>):String {
		if (p.length == 0)
			return noFileString;

		final lines:Int = 4;

		var strs = [];
		for (i in 0...(p.length > lines ? lines-1 : p.length)) {
			var p = p[i];
			strs.push(p.indexOf(cwd) == 0 ? p.substr(cwd.length + 1) : p);
		}
		if (p.length > lines)
			strs.push('...and ${p.length - (lines - 1)} more');
		
		return strs.join("\n");
	}

	override function create() {
		super.create();

		FlxG.mouse.visible = true;

		var bd = new trollui.SlicedSprite(0, 0, Std.int(FlxG.width / 3), Std.int(FlxG.height / 3) + 48, "flixel/flixel-ui/img/chrome.png", [3, 3, 3, 3]);
		bd.screenCenter();
		bd.x = Std.int(bd.x);
		bd.y = Std.int(bd.y);
		bd.scrollFactor.set();
		add(bd);

		inline function setTrackTextFormat(txt:FlxText, padding:Int = 12) {
			txt.scrollFactor.set();
			txt.fieldWidth = bd.width - (txt.x - bd.x) - padding;
			txt.wordWrap = false;
		}

		final trackFileFilter = ['OGG file', '*.ogg'];

		var titleText = new FlxText(bd.x + bd.width / 2, bd.y + 12, "New Song");
		titleText.x -= titleText.width / 2;
		titleText.scrollFactor.set();
		add(titleText);

		/*
		var removeInstTrackButton:FlxButton;
		var removePlayerTrackButton:FlxButton;
		var removeOpponentTrackButton:FlxButton;

		removeInstTrackButton = new FlxButton(0, 0, 'Remove');
		removePlayerTrackButton = new FlxButton(0, 0, 'Remove');
		removeOpponentTrackButton = new FlxButton(0, 0, 'Remove');
		*/

		instTrackButton = new FlxButton(bd.x + 12, bd.y + 12 + 48, 'Browse', function() {
			FileUtil.showOpenMultipleDialog("Select Instrumental Tracks", null, trackFileFilter, setInstPaths);
		});
		
		playerTrackButton = new FlxButton(instTrackButton.x, instTrackButton.y + 60, 'Browse', function() {
			FileUtil.showOpenMultipleDialog("Select Player Tracks", null, trackFileFilter, setPlayerPaths);		
		});
		
		opponentTrackButton = new FlxButton(instTrackButton.x, playerTrackButton.y + 60, 'Browse', function() {
			FileUtil.showOpenMultipleDialog("Select Opponent Tracks", null, trackFileFilter, setOpponentPaths);		
		});

		var dataList:Array<StrNameLabel> = [];
		dataList.push(new StrNameLabel('', '<none>'));
		
		for (id in PackManager.packList)
			dataList.push(new StrNameLabel(id, id));

		var packIdDropdown = new CustomFlxUIDropDownMenu(dataList, function(sel) {
			packId = sel;
		});
		packIdDropdown.setPosition(opponentTrackButton.x, opponentTrackButton.y + 66);
		packIdDropdown.scrollFactor.set();
		
		packId = PackManager.currentPackId;
		packIdDropdown.selectedId = packId;

		////
		instTracksText = new FlxText(instTrackButton.x + instTrackButton.width + 8, instTrackButton.y, noFileString);
		setTrackTextFormat(instTracksText);
		playerTracksText = new FlxText(playerTrackButton.x + playerTrackButton.width + 8, playerTrackButton.y, noFileString);
		setTrackTextFormat(playerTracksText);
		opponentTracksText = new FlxText(opponentTrackButton.x + opponentTrackButton.width + 8, opponentTrackButton.y, noFileString);
		setTrackTextFormat(opponentTracksText);

		////
		var acceptButton = new FlxButton(bd.x + bd.width, bd.y + bd.height, "Accept", accept);
		acceptButton.x -= acceptButton.width + 8;
		acceptButton.y -= acceptButton.height + 12;

		var cancelButton = new FlxButton(acceptButton.x, acceptButton.y, "Cancel", cancel);
		cancelButton.x -= cancelButton.width + 8;
		
		////
		var buttLabel = new FlxText(instTrackButton.x, instTrackButton.y - 12, 'Instrumental');
		buttLabel.scrollFactor.set();
		add(buttLabel);
		add(instTrackButton);
		add(instTracksText);

		var buttLabel = new FlxText(playerTrackButton.x, playerTrackButton.y - 12, 'Player Vocals');
		buttLabel.scrollFactor.set();
		add(buttLabel);
		add(playerTrackButton);
		add(playerTracksText);

		var buttLabel = new FlxText(opponentTrackButton.x, opponentTrackButton.y - 12, 'Opponent Vocals');
		buttLabel.scrollFactor.set();
		add(buttLabel);
		add(opponentTrackButton);
		add(opponentTracksText);

		var buttLabel = new FlxText(packIdDropdown.x, packIdDropdown.y - 12, 'Content Folder');
		buttLabel.scrollFactor.set();
		add(buttLabel);
		add(packIdDropdown);

		add(cancelButton);
		add(acceptButton);

		/*
		Application.current.window.onMouseMove.add((x,y) -> {
			mouseX = x;
			mouseY = y;
			trace("Window mouse:", x, y);
		});
		Application.current.window.onDropFile.add(fileDropped);
		*/
	}

	inline function normalizePaths(ray:Array<String>) {
		for (i in 0...ray.length) {
			ray[i] = Path.normalize(ray[i]);
		}
	}

	function setInstPaths(paths:Array<String>) {
		normalizePaths(paths);
		instTrackPaths = paths;
		instTracksText.text = formatPaths(paths);
		DebugLog.print('inst track $paths');
	}
	function setPlayerPaths(paths:Array<String>) {
		normalizePaths(paths);
		playerTrackPaths = paths;
		playerTracksText.text = formatPaths(paths);
		DebugLog.print('player track $paths');
	}
	function setOpponentPaths(paths:Array<String>) {
		normalizePaths(paths);
		opponentTrackPaths = paths;
		opponentTracksText.text = formatPaths(paths);
		DebugLog.print('opp track $paths');
	}

	public function forceMouseUpdate() @:privateAccess {
		/*
		//var mouseX = FlxG.game.stage.__mouseX;
		//var mouseY = FlxG.game.stage.__mouseY;
		var mouseX:Float = FlxG.game.__getRenderTransform().__transformInverseX(this.mouseX, this.mouseY);
		var mouseY:Float = FlxG.game.__getRenderTransform().__transformInverseY(this.mouseX, this.mouseY);
		FlxG.mouse.setGlobalScreenPositionUnsafe(mouseX, mouseY);
		trace("Forced mouse:", mouseX, mouseY);
		trace("FlxMouse:", FlxG.mouse.x, FlxG.mouse.y);
		*/
	}

	/*
	public function fileDropped(path:String) {
		
		// Forcefully update the mouse position (because of auto pause)
		// TODO: FIGURE ^THIS^ SHIT OUT IT DOESN'T EVEN WORK AND IT'S IMPORTANT HELPPPPPPPPP
		forceMouseUpdate();
		
		trace('Dropped file $path');
		for (i => button in [instTrackButton, playerTrackButton, opponentTrackButton]) {

			if (FlxG.mouse.overlaps(button)) {
				switch(i) {
					case 0: setInstPaths(path);
					case 1: setPlayerPaths(path);
					case 2: setOpponentPaths(path);
				}
				break;
			}
		}
	}
	*/

	public function accept() {
		var trackPaths:Array<String> = [];

		inline function push(paths:Array<String>) {
			for (p in paths) {
				if (p.length != 0)
					trackPaths.push(p);
			}
		}

		push(instTrackPaths);
		push(playerTrackPaths);
		push(opponentTrackPaths);
		
		if (trackPaths.length == 0) {
			var prompt = new Prompt('ERROR!\n\nYou must select at least one audio file', 0, null, null, "OK", "OK");
			openSubState(prompt);
			return;
		}

		////
		inline function getPathFiles(paths:Array<String>):Array<String> {
			var ray = [];
			for (p in paths)
				ray.push(new Path(p).file);
			return ray;
		}

		var trackNames:Array<String> = getPathFiles(trackPaths);

		////
		var nameConflict:Bool = false;
		var conflictInfo:String = "";

		// Check if there are (two) files with the same name but different path
		for (i => name in trackNames) {
			for (i2 => name2 in trackNames) {
				if ((i != i2) && (name == name2) && (name.length != 0) && (trackPaths[i] != trackPaths[i2])) {
					nameConflict = true;
					conflictInfo = '${trackPaths[i]}\n${trackPaths[i2]}';
					break;
				}
			}
			if (nameConflict)
				break;
		}

		if (nameConflict) {
			var prompt = new Prompt('ERROR!\n\nConflicting file names:\n$conflictInfo', 0, null, null, "OK", "OK");
			openSubState(prompt);
			return;
		}

		PackManager.currentPackId = packId;

		chart = ChartData.makeSwagSong();
		chart.song = "ChartingSong";
		song = new ChartingSong(chart);

		for (i in 0...trackPaths.length)
			song.addSongFile(trackPaths[i], trackNames[i]);
		
		chart.tracks.inst = getPathFiles(instTrackPaths);
		chart.tracks.player = getPathFiles(playerTrackPaths);
		chart.tracks.opponent = getPathFiles(opponentTrackPaths);

		onAccept();
	}

	public function cancel() {
		onCancel();
	}

	public dynamic function onAccept() {}
	public dynamic function onCancel() {}
}