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

export type MutationInfo = {
	Rate: number?,
	Radioactive: boolean?,
	RadioactiveOnly: boolean?,
	HasMutation: boolean?,
	HasBeequip: boolean?,
}

export type StatModifier = {
	read Dur: number,
	read Start: number,
}

export type StickerFile = {
	read TypeID: number,
	read IsPlaced: (self: StickerFile) -> boolean,
}

export type Events = {
	-- RemoteEvents
	PlayerActivesCommand: (data: ItemData) -> (),
	StickerPrinterActivate: (egg_name: string) -> (),
	StickerStackActivate: (sticker: StickerFile | "Tickets") -> (),
	PlayerSettingsEvent: (setting: string, value: boolean | string) -> (),
	AutoJellyCancel: () -> (),
	BeequipEvent: (action: "Equip", data: { BeequipIDs: { number }, X: number, Y: number }) -> (boolean?, unknown),
	PlanterModelCollect: (actor_id: number) -> (),
	WindShrineTrigger: () -> (),
	NectarCondenser: (nectar: string) -> (),
	BadgeEvent: (action: "Collect", name: string) -> (),
	PromoCodeEvent: (code: string) -> (),

	-- RemoteFunctions
	WindShrineDonation: (item: string, amount: number) -> (),
	ItemPackageEvent: (action: string, data: EquipData) -> boolean,
	RetrievePlayerStat: (path: { string }) -> unknown,
	GetBondToLevel: (x: number, y: number, item: string) -> (number?, number?, Types.MutationInfo?),
	ConstructHiveCellFromEgg: (
		x: number,
		y: number,
		item: string,
		amount: number,
		until_found: boolean | "Mutation"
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
