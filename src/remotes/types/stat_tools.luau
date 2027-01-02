const Types = require("@s/types")

export type StatTools = {
	CountBees: (data: Types.ClientStatCache?, filter: unknown?) -> number,
	CheckReqs: (data: Types.ClientStatCache?, requirements: { Types.StatReq }) -> boolean,
	GetDiscoveredGiftedTypesCount: (data: Types.ClientStatCache?) -> number?,
	GetDiscoveredGiftedTypesMap: (data: Types.ClientStatCache?) -> { [string]: boolean? }?,
	GetTotalPlaytime: (data: Types.ClientStatCache?, include_offline: boolean?) -> number?,
	CheckIfRoboBearChallengeRoundIsRunning: (data: Types.ClientStatCache?) -> boolean?,
}

export type ItemPack = {
	Category: string,
	Type: string?,
	Amount: number?,
}

export type BlenderRecipe = {
	Time: number,
	AutoCompletePerTicket: number,
	Requirements: { Types.StatReq },
	Ingredients: { { Category: string, Type: string, Amount: number } },
}
