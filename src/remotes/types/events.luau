const Types = require("@s/types")

export type ItemData = {
	Name: Types.Material
		| Types.PlanterTypeDisplayName
		| "Sprinkler Builder"
		| "Coconut"
		| "Micro-Converter"
		| "Whirligig"
		| "Magic Bean",
}

export type EquipData = {
	Type: string,
	Category: string,
	Amount: number?,
}

export type Events = {
	-- RemoteEvents
	PlayerActivesCommand: (data: ItemData) -> (),
	StickerPrinterActivate: (egg_name: string) -> (),
	PlayerSettingsEvent: (setting: string, value: boolean) -> (),
	PlanterModelCollect: (actor_id: number) -> (),
	WindShrineTrigger: () -> (),
	NectarCondenser: (nectar: string) -> (),
	BadgeEvent: (action: "Collect", name: string) -> (),

	-- RemoteFunctions
	WindShrineDonation: (item: string, amount: number) -> (),
	ItemPackageEvent: (action: string, data: EquipData) -> boolean,
	RetrievePlayerStat: (path: { string }) -> unknown,
	GetBondToLevel: (x: number, y: number, item: string) -> (number?, number?),
	ConstructHiveCellFromEgg: (
		x: number,
		y: number,
		item: string,
		amount: number,
		until_gifted: boolean
	) -> (number?, boolean?, Types.Honeycomb?),
	SwapHiveSlots: (
		from_x: number,
		from_y: number,
		to_x: number,
		to_y: number
	) -> (boolean?, unknown, Types.Honeycomb?),
	BlenderCommand: (
		action: "PlaceOrder" | "StopOrder" | "SpeedUpOrder",
		order: { Recipe: string, Count: number }?
	) -> Types.BlenderState?,
}
