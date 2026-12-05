// Shared signed-in routing policy. Errors never mean "no staff role" or "no relationship".
export type RouteContext={confirmed:boolean;staffError:boolean;staffRole:string|null;accountError:boolean;accountType:string|null;accountStatus:string|null;relationshipError:boolean;relationship:{supplier_type:string;status:string}|null};
export type Policy={customer:string;suppliers:readonly string[];requiredRelationship:readonly string[]};
export function destination(c:RouteContext,p:Policy){
 if(!c.confirmed)return "/login?error=unconfirmed";
 if(c.staffError)return "/login?error=configuration";
 if(c.staffRole==="dept_admin")return "/admin";
 if(c.staffRole!==null)return "/login?error=unauthorized";
 if(c.accountError||!c.accountType||![p.customer,...p.suppliers].includes(c.accountType))return "/login?error=unauthorized";
 if(c.accountStatus!=="active")return "/login?error=suspended";
 if(p.suppliers.includes(c.accountType)){
  if(c.relationshipError)return "/login?error=configuration";
  if(c.relationship&&c.relationship.supplier_type!==c.accountType)return "/login?error=unauthorized";
  if(c.relationship?c.relationship.status!=="completed":p.requiredRelationship.includes(c.accountType))return "/invitation";
 }
 return "/portal";
}

// Navigation choice only; actual workspace routes independently enforce authorization.
export function linkedWorkspace(accountType:string,customerType:string,supplierTypes:readonly string[],relation:{supplier_type:string;status:string}|null){
 if(accountType!==customerType||!relation||!supplierTypes.includes(relation.supplier_type))return null;
 if(relation.status==="completed")return "/portal/supplier/overview";
 if(["invited","discussing","accepted"].includes(relation.status))return "/invitation";
 return null;
}
