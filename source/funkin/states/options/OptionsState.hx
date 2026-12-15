package funkin.states.options;

@:noScripting
class OptionsState extends MusicBeatState
{
	override function create()
	{
		add(new funkin.objects.CoolMenuBG('menuDesat', 0xff7FBFFF));
		persistentUpdate = true;

		var daSubstate = new OptionsSubstate();
		daSubstate.goBack = (changedOptions:Array<String>) -> {
			MusicBeatState.switchState(new MainMenuState());
		};
		openSubState(daSubstate);
		super.create();
	}
}