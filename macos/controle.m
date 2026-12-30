// Só para teste: injetado numa CÓPIA do app. Obedece a um arquivo de comandos e deixa a janela quase invisível.
#import <AppKit/AppKit.h>
static NSWindow *principal(void){ for(NSWindow *w in NSApp.windows) if([w.identifier hasPrefix:@"principal"]) return w; return nil; }
static void apertar(NSView *v, NSString *titulo){
  if([v isKindOfClass:NSButton.class] && [((NSButton*)v).title isEqualToString:titulo]) [(NSButton*)v performClick:nil];
  for(NSView *f in v.subviews) apertar(f, titulo);
}
__attribute__((constructor)) static void iniciar(void){
  NSString *arq=@(getenv("MUSE_CMD")?:""); if(!arq.length) return;
  dispatch_async(dispatch_get_main_queue(),^{ [NSTimer scheduledTimerWithTimeInterval:0.02 repeats:YES block:^(NSTimer *t){
    NSWindow *w=principal(); if(w.alphaValue>0.02){ w.alphaValue=0.01; w.ignoresMouseEvents=YES; }
    NSString *c=[NSString stringWithContentsOfFile:arq encoding:NSUTF8StringEncoding error:nil]; if(!c.length) return;
    [NSFileManager.defaultManager removeItemAtPath:arq error:nil];
    if([c hasPrefix:@"fechar"]) [w performClose:nil];
    if([c hasPrefix:@"minimizar"]) [w miniaturize:nil];
    if([c hasPrefix:@"mover"]) [w setFrame:NSMakeRect(120,160,1000,700) display:YES];
    if([c hasPrefix:@"sair"]) [NSApp terminate:nil];
    if([c hasPrefix:@"clicar:"]) { NSString *alvo=[[c substringFromIndex:7] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
      for(NSWindow *j in NSApp.windows) apertar(j.contentView, alvo); }
  }]; });
}
