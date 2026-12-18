import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
Deno.serve(async (req) => {
  const json = (body: unknown, status=200) => Response.json(body,{status});
  if(req.method!=='POST') return json({error:'method'},405);
  const auth=req.headers.get('Authorization')??'';
  const client=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:auth}}});
  const {data:{user}}=await client.auth.getUser();
  if(!user) return json({error:'login required'},401);
  try {
    const {provider,prompt}=await req.json();
    if(typeof prompt!=='string'||prompt.length>4000||!['gemini','openai'].includes(provider)) return json({error:'invalid input'},400);
    const instruction='以臺灣繁體中文規劃旅遊，標示未查證景點、營業時間及費用，不宣稱即時查證，保留休息及交通時間。';
    let text:string;
    if(provider==='openai'){
      const r=await fetch('https://api.openai.com/v1/chat/completions',{method:'POST',headers:{Authorization:`Bearer ${Deno.env.get('OPENAI_API_KEY')}`,'Content-Type':'application/json'},body:JSON.stringify({model:Deno.env.get('OPENAI_MODEL'),messages:[{role:'system',content:instruction},{role:'user',content:prompt}],max_completion_tokens:3000})});
      if(!r.ok) return json({error:'provider unavailable'},502);
      text=(await r.json()).choices[0].message.content;
    }else{
      const model=Deno.env.get('GEMINI_MODEL');
      const r=await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,{method:'POST',headers:{'x-goog-api-key':Deno.env.get('GEMINI_API_KEY')??'','Content-Type':'application/json'},body:JSON.stringify({systemInstruction:{parts:[{text:instruction}]},contents:[{parts:[{text:prompt}]}],generationConfig:{maxOutputTokens:3000}})});
      if(!r.ok) return json({error:'provider unavailable'},502);
      text=(await r.json()).candidates[0].content.parts.map((p:{text:string})=>p.text).join('');
    }
    return json({text});
  }catch{return json({error:'request failed'},500);}
});
