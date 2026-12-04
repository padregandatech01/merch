import Settlement from "@/app/components/settlement-workspace";
export default async function Page({searchParams}:{searchParams:Promise<{status?:string;page?:string;delivery?:string}>}){return <Settlement staff={false} params={await searchParams}/>;}
