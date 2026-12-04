import FinanceCube from "./finance-cube";
export default async function Page({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){return <FinanceCube dept="merch" query={await searchParams}/>;}
