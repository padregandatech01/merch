import Settlement from "@/app/components/settlement-workspace";
export default async function Page({searchParams}:{searchParams:Promise<{status?:string;page?:string;delivery?:string;result?:string}>}){return <Settlement staff={true} params={await searchParams}/>;}
