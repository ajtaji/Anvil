"""One procedure or structure out of a source text, for tools that build a proof from production code."""
import re

def proc(text,name):
 m=re.search(r'(?ms)^Procedure(?:\.i)? '+re.escape(name)+r'\(.*?^EndProcedure',text);assert m,name
 return m[0]
def struct(text,name):
 m=re.search(r'(?ms)^Structure '+name+r'\b.*?^EndStructure',text);assert m,name
 return m[0]
