export const TRIAL_PRODUCT_ID = "com.writingshedpro.trial10day";
export const FULL_ACCESS_PRODUCT_ID = "com.writingshedpro.fullaccess";

export const PRODUCT_SALE_TYPES = new Map([
    ["com.writingshedpro.prosewriter", "prose"],
    ["com.writingshedpro.poetrywriter", "poetry"],
    ["com.writingshedpro.fictionwriter", "fiction"],
    ["com.writingshedpro.dramawriter", "drama"],
    ["com.writingshedpro.journals", "journal"],
    ["com.writingshedpro.allinbundle", "bundle"],
    [TRIAL_PRODUCT_ID, "trial"],
    [FULL_ACCESS_PRODUCT_ID, "fullAccess"],
    ["com.writingshedpro.manuscriptanalyst", "manuscriptAnalyst"],
]);

export const REPORT_PRODUCT_IDS = new Set(
    [...PRODUCT_SALE_TYPES.keys()].filter((productID) => productID !== TRIAL_PRODUCT_ID)
);
