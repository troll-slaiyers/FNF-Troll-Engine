package funkin;

import funkin.data.Song;

import funkin.util.FileUtil;
import haxe.io.Bytes;

import math.CoolMath;

import flixel.math.FlxPoint;
import flixel.util.FlxAxes;
import flixel.util.FlxColor;
import flixel.tweens.FlxEase;
import flixel.util.typeLimit.OneOfTwo;

using StringTools;

/**
	Class for various util functions.  

	Math functions shall go to `CoolMath`  
	File functions shall go to `FileUtil`  
**/
class CoolUtil {
	public static function makeSound(asset:flixel.system.FlxAssets.FlxSoundAsset) {
		var snd = new FlxSound();
		snd.loadEmbedded(asset);
		snd.exists = true;
		FlxG.sound.list.add(snd);
		return snd;
	}

	// TODO: reuse song instances n get rid of this
	public static function indexOfSong(songList:Array<Song>, song:Song):Int {
		// return songList.indexOf(song);
		if (song != null) for (i => s in songList) {
			if (song.songId == s.songId && song.packId == s.packId) {
				return i;
			}
		}
		return -1;
	}

	// TIRED OF WRITING THIS FUCKING SHIT
	public static function updateIndex(curIdx:Int, val:Int, length:Int) {
		curIdx += val;

		if (curIdx < 0)
			curIdx += length;
		else if (curIdx >= length)
			curIdx %= length;

		return curIdx;
	}

	public static function updateDifficultyIndex(curDiffIdx:Int, curDiffId:String, newDiffIds:Array<String>) {
		var idx = newDiffIds.indexOf(curDiffId);
		if (idx != -1)
			return idx;

		idx = newDiffIds.indexOf("normal");
		if (idx != -1)
			return idx;

		idx = newDiffIds.indexOf("hard");
		if (idx != -1)
			return idx;
		
		return curDiffIdx < 0 ? 0 : curDiffIdx;
	}

	public static function prettyInteger(num:Int):String {
		var buf = new StringBuf();

		if (num < 0) {
			num = -num;
			buf.add('-');
		}

		var str = Std.string(num);
		var h = str.length - 1;
		var i = 1;

		buf.add(str.charAt(0));
		while (i < str.length) {
			if (h % 3 == 0) buf.add(',');
			buf.add(str.charAt(i));
			h--; i++;
		}

		return buf.toString();
	}

	public static function structureToMap(st:Dynamic):Map<String, Dynamic> {
		return [
			for (k in Reflect.fields(st)){
				k => Reflect.field(st, k);
			}
		];
	}

	public static function getCommonStringsStart(strings:Array<String>):String {
		var commonCharacters:Int = 0;
		var longest:String = "";

		for (str in strings) {
			var l = str.length;
			if (l > commonCharacters) {
				commonCharacters = l;
				longest = str;
			}
		}

		for (str1 in strings) {
			for (str2 in strings) {
				var commonCharacters2:Int = 0;

				for (i in 0...str1.length) {
					if (str1.fastCodeAt(i) == str2.fastCodeAt(i))
						commonCharacters2++;
					else
						break;
				}

				if (commonCharacters2 < commonCharacters)
					commonCharacters = commonCharacters2;
			}
		}

		return longest.substr(0, commonCharacters);
	}

	public static function alphabeticalSort(a:String, b:String):Int {
		// https://haxe.motion-twin.narkive.com/BxeZgKeh/sort-an-array-string-alphabetically
		a = a.toLowerCase();
		b = b.toLowerCase();
		if (a < b) return -1;
		if (a > b) return 1;
		return 0;	
	}

	public static function stringSort(ordering:Array<String>, a:String, b:String):Int {
		if(a==b) return 0;

		var aHasDefault = ordering.contains(a);
		var bHasDefault = ordering.contains(b);
		if (aHasDefault && bHasDefault)
			return ordering.indexOf(a) - ordering.indexOf(b);
		else if(aHasDefault)
			return 1;
		else if(bHasDefault)
			return -1;
		else
			return alphabeticalSort(a, b);
	}

	public static function customSort<T>(ordering:Array<T>, a:T, b:T):Int {
		if(a==b) return 0;

		var aHasDefault = ordering.contains(a);
		var bHasDefault = ordering.contains(b);
		if (aHasDefault && bHasDefault)
			return ordering.indexOf(a) - ordering.indexOf(b);
		else if(aHasDefault)
			return 1;
		else if(bHasDefault)
			return -1;
		else
			return 0;
	}

	////
	inline public static function blankSprite(width:Float, height:Float, color=0xFFFFFFFF) {
		var spr = new FlxSprite();
		spr.frame = Paths.whitePixel;
		spr.scale.set(width, height);
		spr.updateHitbox();
		spr.color = color;
		return spr;
	}
	
	public static function makeOutlinedGraphic(Width:Int, Height:Int, Color:Int, LineThickness:Int, OutlineColor:Int)
	{
		var rectangle = flixel.graphics.FlxGraphic.fromRectangle(Width, Height, OutlineColor, true);
		rectangle.bitmap.fillRect(
			new openfl.geom.Rectangle(
				LineThickness, 
				LineThickness, 
				Width-LineThickness*2, 
				Height-LineThickness*2
			),
			Color
		);

		return rectangle;
	};

	/**
	 * @param spr The sprite on which to clone the animation
	 * @param ogName Name of the animation to be cloned. 
	 * @param cloneName Name of the resulting clone.
	 * @param force Whether to override the resulting animation, if it exists.
	 */
	public static function cloneSpriteAnimation(spr:FlxSprite, ogName:String, cloneName:String, force:Bool=false)
	{
		var daAnim = spr.animation.getByName(ogName);
		if (daAnim!=null && (force==true || !spr.animation.exists(cloneName)))
			spr.animation.add(cloneName, daAnim.frames, daAnim.frameRate, daAnim.looped, daAnim.flipX, daAnim.flipY);
	}

	@:noCompletion static var _point:FlxPoint = new FlxPoint();

	/** @returns Whether if the mouse is hovering over an object, respecting the camera view bounds **/
	public static function overlapsMouse(object:FlxObject, ?camera:FlxCamera):Bool
	{
		camera ??= FlxG.camera;

		FlxG.mouse.getPositionInCameraView(camera, _point);
		if (camera.containsPoint(_point)) {
			FlxG.mouse.getWorldPosition(camera, _point);
			return object.overlapsPoint(_point, true, camera);
		}

		return false;
	}

	/** @returns Whether the mouse is hovering over a camera's view bounds **/
	public static function mouseOverlapsCamera(camera:FlxCamera):Bool {
		FlxG.mouse.getPositionInCameraView(camera, _point);
		return camera.containsPoint(_point);
	}

	public static function centerOnObject<T:FlxObject>(obj1:T, obj2:FlxObject, axes:FlxAxes = XY):T {
		switch (axes) {
			case X:
				obj1.x = obj2.x + (obj2.width - obj1.width) / 2;
			case Y:
				obj1.y = obj2.y + (obj2.height - obj1.height) / 2;
			case XY:
				obj1.setPosition(obj2.x + (obj2.width - obj1.width) / 2, obj2.y + (obj2.height - obj1.height) / 2);
			case NONE:
		}
		return obj1;
	}

	////
	public static function listFromString(string:String):Array<String>
	{
		string = string.trim();
		if (string.length == 0)
			return [];

		var daList:Array<String> = string.split('\n');
		for (i in 0...daList.length)
			daList[i] = daList[i].trim();
		
		return daList;
	}
	public static function coolTextFile(path:String):Array<String>
	{
		var rawList = Paths.getContent(path);
		return (rawList == null) ? [] : listFromString(rawList);
	}

	public static function dominantColor(sprite:flixel.FlxSprite):FlxColor {
		final alphaTolerance:Int = 10; // 0 - 255

		var colorCount:Map<Int, Int> = [];
		for (col in 0...sprite.frameWidth) {
			for (row in 0...sprite.frameHeight) {
				var pixelColor:FlxColor = sprite.pixels.getPixel32(col, row);
				if (pixelColor.alpha >= alphaTolerance) {
					pixelColor.alpha = 255;	
					colorCount[pixelColor] = colorCount.exists(pixelColor) ? colorCount[pixelColor] + 1 : 1;
				}
			}
		}
		colorCount[0xFF000000] = 0;

		var maxCount:Int = 0;
		var maxKey:Int = 0; // most occurring color
		for (key in colorCount.keys()) {
			if (colorCount[key] >= maxCount) {
				maxCount = colorCount[key];
				maxKey = key;
			}
		}

		colorCount.clear();
		return maxKey;
	}

	////
	public static function colorFromString(str:String):FlxColor
	{
		var r = Std.parseInt("0x"+str.substr(-6, 2));
		var g = Std.parseInt("0x"+str.substr(-4, 2));
		var b = Std.parseInt("0x"+str.substr(-2, 2));
		var a = (str.length < 6) ? 255 : Std.parseInt("0x"+str.substr(-8, 2));

		return FlxColor.fromRGB(r, g, b, a);
	}

	// could probably use a macro
	public static function getEaseFromString(?name:String):EaseFunction
	{
		return switch(name)
		{
 			case "backIn": FlxEase.backIn;
 			case "backInOut": FlxEase.backInOut;
 			case "backOut": FlxEase.backOut;
 			case "bounceIn": FlxEase.bounceIn;
 			case "bounceInOut": FlxEase.bounceInOut;
 			case "bounceOut": FlxEase.bounceOut;
 			case "circIn": FlxEase.circIn;
 			case "circInOut": FlxEase.circInOut;
 			case "circOut": FlxEase.circOut;
 			case "cubeIn": FlxEase.cubeIn;
 			case "cubeInOut": FlxEase.cubeInOut;
 			case "cubeOut": FlxEase.cubeOut;
 			case "elasticIn": FlxEase.elasticIn;
 			case "elasticInOut": FlxEase.elasticInOut;
 			case "elasticOut": FlxEase.elasticOut;
 			case "expoIn": FlxEase.expoIn;
 			case "expoInOut": FlxEase.expoInOut;
 			case "expoOut": FlxEase.expoOut;
 			case "quadIn": FlxEase.quadIn;
 			case "quadInOut": FlxEase.quadInOut;
 			case "quadOut": FlxEase.quadOut;
 			case "quartIn": FlxEase.quartIn;
 			case "quartInOut": FlxEase.quartInOut;
 			case "quartOut": FlxEase.quartOut;
 			case "quintIn": FlxEase.quintIn;
 			case "quintInOut": FlxEase.quintInOut;
 			case "quintOut": FlxEase.quintOut;
 			case "sineIn": FlxEase.sineIn;
 			case "sineInOut": FlxEase.sineInOut;
 			case "sineOut": FlxEase.sineOut;
 			case "smoothStepIn": FlxEase.smoothStepIn;
 			case "smoothStepInOut": FlxEase.smoothStepInOut;
 			case "smoothStepOut": FlxEase.smoothStepOut;
 			case "smootherStepIn": FlxEase.smootherStepIn;
 			case "smootherStepInOut": FlxEase.smootherStepInOut;
 			case "smootherStepOut": FlxEase.smootherStepOut;

 			case "instant": (t:Float) -> return 1.0;
			default: FlxEase.linear;
		}
	}

	public static function parseFloatArray(str:String):Array<Float> {
		var arr = new Array<Float>();
		for (s in str.split(',')) {
			if (s.length != 0) {
				arr.push(Std.parseFloat(s));
			}
		}
		return arr;
	}
	
	public static function parseIntArray(str:String):Array<Int> {
		var arr = new Array<Int>();
		for (s in str.split(',')) {
			if (s.length != 0) {
				arr.push(Std.parseInt(s));
			}
		}
		return arr;
	}

	public static inline function browserLoad(site:String) {
		flixel.FlxG.openURL(site);
	}

	// https://community.haxe.org/t/clone-a-class-instance/3747/5
	// shoutout random guy on haxe fourm
    public static function copyClass<T>(c:T):T {
        var cls:Class<T> = Type.getClass(c);
        var inst:T = Type.createEmptyInstance(cls);
        var fields = Type.getInstanceFields(cls);

        for (field in fields) {
            var val:Dynamic = Reflect.field(c,field);
            if (!Reflect.isFunction(val)) {
                if (val is Array) {
                    Reflect.setField(inst,field,val.copy()); // WHAT THE FUCK HAXE??
                }
                else{
                    Reflect.setField(inst,field,val);
                }
            }
        }
        return inst;
    }

	public static function formatMemory(Bytes:Float):String {
		var units:Int = 0;
		while (Bytes >= 1024) {
			Bytes /= 1024;
			units++;
		}

		return Math.fround(Bytes * 100) / 100 + switch (units) {
			case 0: "Bytes";
			case 1: "kB";
			case 2: "MB";
			default: "GB";
		};
	}

	////
	#if ALLOW_DEPRECATION
	@:deprecated @:noCompletion inline public static function safeSaveFile(path:String, content:OneOfTwo<String, Bytes>):Bool
		return FileUtil.safeSaveFile(path, content);

	@:deprecated @:noCompletion inline public static function getSystemPath(?path:String):String
		return FileUtil.getSystemPath(path);

	@:deprecated @:noCompletion inline public static function showOpenMultipleDialog(title:String = "Open Files", ?defaultPath:String, ?filters:Array<String>, ?onSelect:(paths:Array<String>)->Void, ?onCancel:Void->Void):Void
		return FileUtil.showOpenMultipleDialog(title, defaultPath, filters, onSelect, onCancel);
	
	@:deprecated @:noCompletion inline public static function showOpenDialog(title:String = "Open File", ?defaultPath:String, ?filters:Array<String>, ?onOpen:(bytes:Bytes)->Void, ?onSelect:(path:String)->Void, ?onCancel:Void->Void):Void
		return FileUtil.showOpenDialog(title, defaultPath, filters, onOpen, onSelect, onCancel);

	@:deprecated @:noCompletion inline public static function showSaveDialog(content:OneOfTwo<String, Bytes>, title:String = "Save File", ?defaultPath:String, ?filters:Array<String>, ?onSave:(path:String)->Void, ?onCancel:Void->Void):Void
		return FileUtil.showSaveDialog(content, title, defaultPath, filters, onSave, onCancel);

	@:deprecated @:noCompletion inline public static function coolLerp(current:Float, target:Float, elapsed:Float):Float
		return CoolMath.coolLerp(current, target, elapsed);

	@:deprecated @:noCompletion inline public static function scale(x:Float, lower1:Float, higher1:Float, lower2:Float, higher2:Float):Float
		return CoolMath.scale(x, lower1, higher1, lower2, higher2);

	@:deprecated @:noCompletion inline public static function quantizeAlpha(f:Float, interval:Float):Float
		return CoolMath.quantizeAlpha(f, interval);

	@:deprecated @:noCompletion inline public static function quantize(f:Float, snap:Float):Float
		return CoolMath.quantize(f, snap);

	@:deprecated @:noCompletion inline public static function snap(f:Float, snap:Float):Float
		return CoolMath.snap(f, snap);

	@:deprecated @:noCompletion inline public static function boundTo(value:Float, min:Float, max:Float):Float
		return CoolMath.boundTo(value, min, max);

	@:deprecated @:noCompletion inline public static function clamp(n:Float, lower:Float, higher:Float):Float
		return CoolMath.clamp(n, lower, higher);

	@:deprecated @:noCompletion inline public static function floorDecimal(value:Float, decimals:Int):Float
		return CoolMath.floorDecimal(value, decimals);

	@:deprecated @:noCompletion inline public static function rotate(x:Float, y:Float, rads:Float, ?point:FlxPoint):FlxPoint
		return CoolMath.rotate(x, y, rads, point);
	#end
}
